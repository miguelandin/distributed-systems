# Práctica 3 · Red social multimedia en AWS

**Alternativa elegida:** Opción B · **Región:** `us-east-1` · **VPC:** predeterminada
**Vídeo de demostración:** [demo.mp4](https://github.com/miguelandin/distributed-systems/releases/download/assignment3-video/demo.mp4)
**Paso a paso del despliegue:** [CHANGELOG.md](CHANGELOG.md)

---

## 1. Diagrama y justificación de la alternativa

```mermaid
flowchart TB
    U["Navegador del usuario<br/>HTML · CSS · JS"]

    subgraph AWS["AWS Cloud · us-east-1"]
      subgraph VPC["VPC predeterminada"]
        EC2["<b>p3-ec2</b><br/>Ubuntu 24 · Apache2"]
        subgraph L["AWS Lambda · 5 Function URLs · capa p3-layer-pymysql"]
          L1["p3-social-login"]
          L2["p3-social-validate-session"]
          L3["p3-social-upload-url"]
          L4["p3-social-create-post"]
          L5["p3-social-get-posts"]
        end
        RDS[("<b>p3-rds-mariadb</b><br/>usuarios · sesiones · publicaciones")]
        VPCE["<b>p3-vpce-s3</b><br/>Gateway Endpoint"]
      end
      S3[("<b>p3-s3-miguelandin</b><br/>bucket privado")]
    end

    U -- "HTTP · carga de la web" --> EC2
    U -- "HTTPS · API + token" --> L
    U -. "HTTPS · URLs prefirmadas" .-> S3
    EC2 -- "TLS :3306" --> RDS
    L -- "TLS :3306" --> RDS
    L --> VPCE --> S3
```

Desde el navegador salen tres caminos distintos:

1. **Frontend:** el navegador descarga `index.html`, `styles.css` y `app.js` desde Apache en EC2. EC2 no ejecuta lógica de la aplicación.
2. **API:** el login, las sesiones y las publicaciones se resuelven en las Lambdas, a las que el navegador llama directamente por HTTPS a través de sus Function URLs.
3. **Multimedia:** las imágenes y los vídeos viajan directamente entre el navegador y S3 mediante URLs prefirmadas. Ni EC2 ni Lambda manejan los ficheros.

### Por qué la Opción B

| Criterio | Opción A | Opción B (elegida) |
| :--- | :--- | :--- |
| Backend | Una sola Lambda con todas las operaciones | Cinco Lambdas, una por operación |
| Autenticación | Usuario y contraseña en **cada** petición | Contraseña solo en el login; después, un token que caduca en 1 h |
| Lo que se guarda en RDS | Hash de la contraseña | Hash de la contraseña y hash SHA-256 del token |
| Fuerza bruta | Sin protección | Bloqueo de 5 min tras 3 intentos fallidos |
| Escalado | Todas las operaciones escalan juntas | Cada función escala según su propia carga |

He elegido la B porque separa responsabilidades (un fallo o cambio en `get-posts` no afecta al login), evita que la contraseña viaje en cada petición y añade el bloqueo temporal. El coste es más configuración: cinco funciones, cada una con su capa, VPC, variables de entorno y CORS, y un ciclo de vida de tokens que hay que gestionar.

---

## 2. Inventario `p3-*`

| Recurso | Servicio | Configuración | Función |
| :--- | :--- | :--- | :--- |
| `p3-sg-ec2`, `p3-sg-lambda`, `p3-sg-rds` | Security Groups | VPC predeterminada | Filtrar el tráfico entre los servicios (ver apartado 3) |
| `p3-ec2` | EC2 | `t3.micro`, Ubuntu 24, Apache2 | Servir el frontend y preparar el entorno (crear el esquema SQL y empaquetar la capa) |
| `p3-rds-mariadb` | RDS | MariaDB, `db.t4g.micro`, 20 GB, Single-AZ, sin acceso público | Guardar usuarios, sesiones y publicaciones ([esquema](assets/code/create-db.sql)) |
| `p3-s3-miguelandin` | S3 | Acceso público bloqueado, ACLs deshabilitadas, SSE-S3, CORS | Guardar las imágenes y los vídeos |
| `p3-vpce-s3` | VPC Endpoint | Gateway, `com.amazonaws.us-east-1.s3` | Dar acceso a S3 a las Lambdas de la VPC sin NAT Gateway |
| `p3-layer-pymysql` | Lambda Layer | `PyMySQL` + `global-bundle.pem` | Conector y certificado TLS de RDS para las cinco Lambdas |
| `p3-social-login` | Lambda (POST) | Python 3.14, 15 s, VPC | Comprueba las credenciales, aplica el bloqueo y emite el token ([código](assets/code/social_login.py)) |
| `p3-social-validate-session` | Lambda (GET) | ″ | Comprueba que el token existe, no ha caducado y no está revocado ([código](assets/code/social_validate_session.py)) |
| `p3-social-upload-url` | Lambda (POST) | ″ | Valida tipo y tamaño y devuelve una URL prefirmada PUT ([código](assets/code/social_upload_url.py)) |
| `p3-social-create-post` | Lambda (POST) | ″ | Comprueba que el fichero es del usuario y existe en S3, y guarda la publicación ([código](assets/code/social_create_post.py)) |
| `p3-social-get-posts` | Lambda (GET) | ″ | Lista las publicaciones propias y genera URLs prefirmadas GET ([código](assets/code/social_get_posts.py)) |

|        Funciones Lambda        |          Tablas y usuarios en RDS           |
| :----------------------------: | :-----------------------------------------: |
| ![Lambdas](assets/lambdas.png) | ![Tablas y usuarios](assets/db-created.png) |

### 2.1 Base de datos `p3_redsocial`

* **`usuarios`:** `leon1` y `leon2`, con su sal aleatoria y su hash **PBKDF2-HMAC-SHA256** (100.000 iteraciones). Los campos `intentos_fallidos` y `bloqueado_hasta` implementan el bloqueo temporal.
* **`sesiones`:** guarda el **hash SHA-256** del token (nunca el token en claro), su caducidad (`expira_en`) y si está revocado (`revocado`).
* **`publicaciones`:** guarda el texto (máx. 1.000 caracteres), el autor, la fecha, la **clave** del objeto en S3 y si es imagen o vídeo. No guarda URLs: se generan en cada lectura.

### 2.2 Funciones Lambda

Todas comparten la capa `p3-layer-pymysql`, el rol `LabRole`, la VPC con `p3-sg-lambda` y una Function URL con CORS limitado al origen del frontend. Las cuatro funciones privadas obtienen el `usuario_id` **siempre a partir del token**, nunca de un dato enviado por el cliente.

* **`p3-social-login`:** recalcula el hash PBKDF2 con la sal del usuario y lo compara en tiempo constante. Si falla, suma un intento y al tercero bloquea la cuenta 5 minutos (`429`). Si acierta, genera un token aleatorio de 256 bits, guarda su hash con caducidad de 1 hora y devuelve el token.
* **`p3-social-validate-session`:** recibe `Authorization: Bearer <token>`, calcula su hash y comprueba en `sesiones` que existe, no está revocado y no ha caducado. Devuelve el `username` o `401`.
* **`p3-social-upload-url`:** acepta solo `image/jpeg`, `image/png`, `image/webp` (≤ 10 MiB) y `video/mp4` (≤ 50 MiB). Genera la clave `uploads/<usuario_id>/<uuid>.<ext>` y una URL prefirmada PUT válida 180 s.
* **`p3-social-create-post`:** si la publicación lleva fichero, comprueba que su clave empieza por `uploads/<usuario_id>/` (si no, `403`). Después consulta S3 con `head_object` para confirmar que el fichero existe y que su tipo y tamaño **reales** cumplen los límites. Solo entonces inserta la publicación.
* **`p3-social-get-posts`:** devuelve las publicaciones del usuario ordenadas por `fecha DESC` y, para las que tienen fichero, una URL prefirmada GET válida 300 s.

### 2.3 Frontend

Página única en `/var/www/html/`, creada con [create_index.sh](assets/code/create_index.sh), [create_style.sh](assets/code/create_style.sh) y [create_app.sh](assets/code/create_app.sh). Guarda el token en `sessionStorage` (nunca la contraseña), comprueba tipo y tamaño del fichero antes de subirlo y publica en tres pasos: `upload-url` → `PUT` directo a S3 → `create-post`. **Cerrar sesión** borra el token del navegador, y cualquier respuesta `401` devuelve al usuario a la pantalla de login.

---

## 3. Red y permisos

### 3.1 Security Groups

| Grupo | Entrada permitida | Motivo |
| :--- | :--- | :--- |
| `p3-sg-ec2` | TCP 22 (SSH) y TCP 80 (HTTP) | Administrar la máquina y servir la web |
| `p3-sg-lambda` | Ninguna | A las Lambdas solo se llega por su Function URL, gestionada por AWS. Solo necesitan salida hacia RDS y S3 |
| `p3-sg-rds` | TCP 3306 solo desde `p3-sg-ec2` y `p3-sg-lambda` | La base de datos no es accesible desde Internet ni desde otros recursos de la VPC |

![Security Groups](assets/sg-evidence.png)

### 3.2 Acceso privado a S3

Las Lambdas están dentro de la VPC para poder llegar a RDS, que no tiene IP pública. Al estar dentro de la VPC pierden la salida a Internet, y no hay NAT Gateway. El **Gateway Endpoint** `p3-vpce-s3` añade a la tabla de rutas principal (que cubre las 6 subredes) un camino privado hacia S3. Es lo que permite que `p3-social-create-post` haga `head_object` sobre el bucket.

El bucket es privado: cualquier acceso sin firma devuelve `403`. Su CORS solo admite `PUT` y `GET` desde el origen del frontend en EC2. CORS no concede permisos; solo permite al navegador hacer la petición desde ese origen. El permiso real lo da la firma de la URL.

|               VPC Endpoint               |        CORS del bucket        |
| :--------------------------------------: | :---------------------------: |
| ![VPC Endpoint](assets/vpce-created.png) | ![CORS](assets/CORS-conf.png) |

### 3.3 Permisos y credenciales

* Las Lambdas usan el rol **`LabRole`**, del que salen los permisos sobre S3 y la firma de las URLs prefirmadas. No hay claves de AWS en el código ni en el frontend.
* Las Lambdas conectan a RDS con el usuario **`p3app`**, no con `admin`. Solo tiene `SELECT/INSERT/UPDATE/DELETE` sobre `p3_redsocial` y está creado con `REQUIRE SSL`, así que no puede modificar el esquema ni conectarse sin TLS.
* Los datos de conexión (`DB_HOST`, `DB_USER`, `DB_PASSWORD`, `DB_NAME`) y el nombre del bucket (`BUCKET_NAME`) se pasan por **variables de entorno**, no están en el código.

![Variables de entorno](assets/env-variables.png)

### 3.4 Cifrado

| Tramo | Protección |
| :--- | :--- |
| Navegador → Lambda | HTTPS (Function URLs) |
| Navegador ↔ S3 | HTTPS (URLs prefirmadas) |
| Lambda / EC2 → RDS | TLS que verifica el certificado del servidor con `global-bundle.pem` |
| Objetos en S3 | Cifrado en reposo SSE-S3 |
| Contraseñas y tokens en RDS | PBKDF2 con sal y SHA-256 |

---

## 4. Evidencias de pruebas

### 4.1 Infraestructura

| SSH a `p3-ec2` | Apache operativo | Conexión TLS a RDS | S3 sin firma → 403 |
| :---: | :---: | :---: | :---: |
| ![SSH\|279](assets/ssh-evidence.png) | ![Apache](assets/web-evidence.png) | ![RDS](assets/db-connection-evidence.png) | ![403](assets/access-not-granted.png) |

### 4.2 Backend

El script [test_lambdas.sh](assets/code/test_lambdas.sh) llama a las cinco Lambdas con `curl`, sin pasar por el frontend. El resultado está en [test_lambdas.log](assets/code/test_lambdas.log).

| Prueba | Esperado | Obtenido |
| :--- | :-: | :-: |
| Login correcto (`leon1`) | 200 + token | ✅ 200 |
| Token válido / token inventado | 200 / 401 | ✅ 200 / 401 |
| URL prefirmada PUT y subida a S3 | 200 / 200 | ✅ 200 / 200 |
| Crear publicación con fichero propio / ajeno (`uploads/2/…`) | 201 / 403 | ✅ 201 / 403 |
| Listar publicaciones y abrir la URL prefirmada GET | 200 / 200 | ✅ 200 / 200 |
| Abrir el mismo objeto sin firma | 403 | ✅ 403 |
| `leon2` no ve las publicaciones de `leon1` | 0 | ✅ 0 |
| 3 logins fallidos y después la contraseña correcta | 401 ×3, 429 | ✅ 429 ×4 (*) |

(*) En esa ejecución `leon2` seguía bloqueado por una ejecución anterior hecha menos de 5 minutos antes, por eso todos los intentos devuelven 429, incluido el que lleva la contraseña correcta. La secuencia completa se ve en el vídeo.

### 4.3 Pruebas mínimas del enunciado

| Prueba exigida | Evidencia |
| :--- | :--- |
| Acceso a Apache | Captura de Apache, vídeo |
| Conectividad Lambda–RDS | Login, validación de sesión y creación de publicación (4.2) |
| Conectividad Lambda–S3 | Creación de publicación con `head_object` (4.2) |
| S3 denegado sin firma y URL prefirmada válida | Captura del 403 y pruebas de lectura (4.2) |
| Login correcto e incorrecto | 4.2, vídeo |
| Publicación de texto, imagen y vídeo | Vídeo |
| Listado privado con dos usuarios | 4.2 (`leon2` ve 0 publicaciones), vídeo |
| Cierre de sesión y rechazo de peticiones no autenticadas | Token inventado → 401 (4.2), vídeo |
| Tokens inválidos o caducados | Token inventado → 401 (4.2); el frontend vuelve al login ante cualquier 401 |
| Bloqueo temporal | 4.2, vídeo |

En el vídeo se ven además las peticiones a las Function URLs y a S3 en **F12 → Red**, y el rechazo de textos de más de 1.000 caracteres y de ficheros demasiado grandes.

---

## 5. Qué cambiaría ante un aumento de usuarios

| Problema al crecer | Cambio | Por qué |
| :--- | :--- | :--- |
| Cada invocación de Lambda abre una conexión nueva con RDS; con mucha concurrencia se agotan las conexiones | **RDS Proxy** | Reutiliza un conjunto de conexiones compartido entre todas las Lambdas |
| RDS es un punto único de fallo y recibe todas las lecturas | **Multi-AZ** y **réplica de lectura** para `get-posts` | Alta disponibilidad y reparto de la carga de lectura |
| EC2 es un punto único de fallo, sirve por HTTP y hay que mantener el sistema operativo | **S3 + CloudFront** con certificado HTTPS | Frontend sin servidor, con caché cerca del usuario y HTTPS |
| Cinco URLs sueltas, sin límite de peticiones | **API Gateway** | Una sola API, límite de peticiones por cliente y validación del token en un único sitio |

---

## 6. Procedimiento de limpieza

RDS sigue cobrando el almacenamiento aunque esté detenida, así que tras la evaluación se borra todo. El orden respeta las dependencias entre recursos:

1. **Lambdas:** las cinco funciones (con sus Function URLs) y después la capa `p3-layer-pymysql`. Al borrarlas, AWS libera sus interfaces de red en la VPC.
2. **S3:** vaciar el bucket `p3-s3-miguelandin` (no se puede borrar si tiene objetos) y borrarlo.
3. **VPC Endpoint:** borrar `p3-vpce-s3`, lo que quita también su ruta de la tabla de rutas.
4. **RDS:** borrar `p3-rds-mariadb` sin *snapshot* final ni copias automáticas, para que no quede almacenamiento facturado.
5. **EC2:** terminar `p3-ec2` y liberar su IP elástica (una IP elástica sin asociar también tiene coste).
6. **Security Groups:** primero `p3-sg-rds`, porque hace referencia a los otros dos, y después `p3-sg-lambda` y `p3-sg-ec2`.
7. **CloudWatch:** borrar los grupos de logs `/aws/lambda/p3-social-*`.
