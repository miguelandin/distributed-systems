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

He elegido la **Opción B** por estos motivos:

* **Separación de responsabilidades:** cada una de las cinco Lambdas hace una sola operación y escala por separado.
* **Sesiones con token:** la contraseña se envía solo en el login. Después se usa un token aleatorio que caduca en 1 hora y del que RDS solo guarda el hash SHA-256.
* **Más seguridad en el acceso:** las contraseñas se guardan con PBKDF2 y sal, y la cuenta se bloquea 5 minutos tras 3 intentos fallidos.

A cambio, requiere más configuración (cinco funciones) y gestionar el ciclo de vida de los tokens.

---

## 2. Inventario `p3-*`

| Recurso | Servicio | Configuración | Función |
| :--- | :--- | :--- | :--- |
| `p3-sg-ec2`, `p3-sg-lambda`, `p3-sg-rds` | Security Groups | VPC predeterminada | Filtrar el tráfico entre los servicios (ver apartado 3) |
| `p3-ec2` | EC2 | `t3.micro`, Ubuntu 24, Apache2 | Servir el frontend y preparar el entorno (crear el esquema SQL y empaquetar la capa) |
| `p3-rds-mariadb` | RDS | MariaDB, `db.t4g.micro`, Single-AZ, sin acceso público | Guardar usuarios, sesiones y publicaciones ([esquema](assets/code/create-db.sql)) |
| `p3-s3-miguelandin` | S3 | Acceso público bloqueado, SSE-S3, CORS | Guardar las imágenes y los vídeos |
| `p3-vpce-s3` | VPC Endpoint | Gateway, `com.amazonaws.us-east-1.s3` | Dar acceso a S3 a las Lambdas de la VPC sin NAT Gateway |
| `p3-layer-pymysql` | Lambda Layer | `PyMySQL` + `global-bundle.pem` | Conector y certificado TLS de RDS para las cinco Lambdas |
| `p3-social-login` | Lambda (POST) | Python 3.14, 15 s, VPC | Comprueba las credenciales, aplica el bloqueo y emite el token ([código](assets/code/social_login.py)) |
| `p3-social-validate-session` | Lambda (GET) | ″ | Comprueba que el token existe, no ha caducado y no está revocado ([código](assets/code/social_validate_session.py)) |
| `p3-social-upload-url` | Lambda (POST) | ″ | Valida tipo y tamaño y devuelve una URL prefirmada PUT ([código](assets/code/social_upload_url.py)) |
| `p3-social-create-post` | Lambda (POST) | ″ | Comprueba que el fichero es del usuario y existe en S3, y guarda la publicación ([código](assets/code/social_create_post.py)) |
| `p3-social-get-posts` | Lambda (GET) | ″ | Lista las publicaciones propias y genera URLs prefirmadas GET ([código](assets/code/social_get_posts.py)) |

El frontend (`index.html`, `styles.css`, `app.js`) se crea con [create_index.sh](assets/code/create_index.sh), [create_style.sh](assets/code/create_style.sh) y [create_app.sh](assets/code/create_app.sh).

|        Funciones Lambda        |          Tablas y usuarios en RDS           |
| :----------------------------: | :-----------------------------------------: |
| ![Lambdas](assets/lambdas.png) | ![Tablas y usuarios](assets/db-created.png) |

---

## 3. Red y permisos

**Security Groups**

| Grupo | Entrada permitida |
| :--- | :--- |
| `p3-sg-ec2` | TCP 22 (SSH) y TCP 80 (HTTP) |
| `p3-sg-lambda` | Ninguna (a las Lambdas solo se llega por su Function URL) |
| `p3-sg-rds` | TCP 3306 solo desde `p3-sg-ec2` y `p3-sg-lambda` |

![Security Groups](assets/sg-evidence.png)

**Acceso a S3:** las Lambdas están en la VPC para llegar a RDS, así que no tienen salida a Internet. El Gateway Endpoint `p3-vpce-s3` añade a la tabla de rutas un camino privado hacia S3. El bucket es privado y su CORS solo admite `PUT`/`GET` desde el origen del frontend en EC2.

|               VPC Endpoint               |        CORS del bucket        |
| :--------------------------------------: | :---------------------------: |
| ![VPC Endpoint](assets/vpce-created.png) | ![CORS](assets/CORS-conf.png) |

**Permisos y credenciales**

* Las Lambdas usan el rol `LabRole`, del que salen los permisos sobre S3 y la firma de las URLs. No hay claves de AWS en el código ni en el frontend.
* Las Lambdas conectan a RDS con el usuario `p3app`, que no es `admin`: solo tiene `SELECT/INSERT/UPDATE/DELETE` sobre `p3_redsocial` y está creado con `REQUIRE SSL`. Sus datos se pasan por variables de entorno.
* Todas las conexiones a RDS van por TLS y verifican el certificado con `global-bundle.pem`. Las Function URLs y las URLs prefirmadas van por HTTPS.

![Variables de entorno](assets/env-variables.png)

---

## 4. Evidencias de pruebas

**Infraestructura**

| SSH a `p3-ec2` | Apache operativo | Conexión TLS a RDS | S3 sin firma → 403 |
| :---: | :---: | :---: | :---: |
| ![SSH\|279](assets/ssh-evidence.png) | ![Apache](assets/web-evidence.png) | ![RDS](assets/db-connection-evidence.png) | ![403](assets/access-not-granted.png) |

**Backend:** [test_lambdas.sh](assets/code/test_lambdas.sh) → [test_lambdas.log](assets/code/test_lambdas.log)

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

**Frontend (vídeo):** publicación de texto, imagen y vídeo; listado privado con los dos usuarios; rechazo de textos de más de 1.000 caracteres y de ficheros demasiado grandes; cierre de sesión y bloqueo temporal. Las peticiones se identifican en **F12 → Red**.

---

## 5. Qué cambiaría ante un aumento de usuarios

* **RDS Proxy:** cada invocación de Lambda abre una conexión nueva con RDS y, con mucha concurrencia, se agotarían las conexiones disponibles. El proxy las reutiliza.
* **RDS Multi-AZ y réplica de lectura:** quita el punto único de fallo y saca las lecturas de `get-posts` de la instancia principal.
* **Frontend en S3 + CloudFront con HTTPS:** EC2 deja de ser un punto único de fallo y no hay servidor que mantener.
* **API Gateway:** agrupa las cinco URLs en una sola API, permite limitar las peticiones y centraliza la validación del token.

---

## 6. Procedimiento de limpieza

RDS sigue cobrando el almacenamiento aunque esté detenida, así que tras la evaluación se borra todo en este orden:

1. Las cinco Lambdas y la capa `p3-layer-pymysql`.
2. Vaciar y borrar el bucket `p3-s3-miguelandin`.
3. El VPC Endpoint `p3-vpce-s3`.
4. `p3-rds-mariadb`, sin *snapshot* final.
5. Terminar `p3-ec2` y liberar su IP elástica.
6. Los Security Groups: primero `p3-sg-rds`, después `p3-sg-lambda` y `p3-sg-ec2`.
7. Los grupos de logs `/aws/lambda/p3-social-*` de CloudWatch.
