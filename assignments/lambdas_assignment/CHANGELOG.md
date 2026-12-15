
## Creación de red, EC2 y RDS
#### Empezamos la práctica creando un nuevos secutity groups que se usarán en los diferentes servicios a lo largo de la práctica. Todos serán sobre la misma VPC (la default):
1. `p3-sg-ec2`: Para el EC2 que se instanciará, permite ssh en el 22 y http en el 80.
3. `p3-sg-lambda`: Sin reglas de entrada.
2. `p3-sg-rds`: MySQL en el 3306 para `p3-sg-ec2` y `p3-sg-lambda`.

- Deberíamos de terminar con estos tres grupos [evidencia](assets/sg-evidence.png)

#### Ahora vamos a lanzar la base de datos:
Vamos a RDS → Databases → Create database:
1. Standard y motor MariaDB. He elegido MariaDB en vez de MySQL porque es de código abierto y funciona con la misma sintaxis que con MySQL.
2. Plantilla de capa gratuita.
3. Identifier: `p3-rds-mysql`.
4. Nombre de usuario maestro `admin`.
5. Contraseña autoadministrada.
6. Instancia de tipo `db.t4g.micro`.
7. Almacenamiento de 20Gb y con el auto escalado deshabilitado.
8. VPC default, security group `p3-sg-rds` y acceso público no.

#### Pasamos a la instancia EC2:
Va a ser un Ubuntu server 24, llamado `p3-ec2`, con un `t3.micro`, la VPC default con el grupo de seguridad `p3-sg-ec2`.
Como siempre, configuramos el archivo `.ssh/config` para que sea más fácil conectarse:
```java
Host server
    Hostname <ip>
    User ubuntu
    IdentityFile ~/.ssh/<file.pem>
```

Ahora nos conectamos por ssh como vemos aquí [evidence](assets/ssh-evidene.png)

#### Configuración de la máquina:
1. Actualizamos, descargamos apache y el certificado TLS:
```bash
sudo apt update && sudo apt install -y apache2 mariadb-client python3-pip zip
curl -fsS https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem -o global-bundle.pem
```

- Para ver que ha funcionado es tan fácil como mirar la ip pública del navegador y ver que tiene la página web de por defecto de apache: [evidencia](assets/web-evidence.png)

2. Conectarnos a la base de datos MariaDB:
```bash
mysql -h p3-rds-mariadb.ccd468kjdjux.us-east-1.rds.amazonaws.com -P 3306 -u admin -p --ssl-verify-server-cert --ssl-ca=./global-bundle.pem
```

- Protip: Mirar en la base de datos creada → Conectarse mediante fragmento de código. Ahí aparece el comando que tienes que poner en la terminal para conectarse (en cada caso es distinto).

- Si se ha conseguido establecer conexión (usando la contraseña que pusimos) verás [esto](assets/db-conecction-evidence.png).

3. Ejecutamos el script que tenemos [aquí](assets/code/create-db.sql) para crear la base de datos.

4. Salimos de MariaDB y ejecutamos este comando para generar dos comandos que pegaremos de nuevo desde MariaDB para insertar dos usuarios nuevos con sal:

**Generar los comandos**
```bash
python3 -c '
import hashlib, os
for user, pwd in [("leon1", "PassLeon1!"), ("leon2", "PassLeon2!")]:
    salt = os.urandom(16)
    dk = hashlib.pbkdf2_hmac("sha256", pwd.encode(), salt, 100000)
    print(f"INSERT INTO usuarios (username, password_hash, salt) VALUES (\x27{user}\x27, \x27{dk.hex()}\x27, \x27{salt.hex()}\x27);")
'
```

**Desde MariaDB, insertar los 2 usuarios**
```mariadb
USE p3_redsocial;

INSERT INTO usuarios (username, password_hash, salt) VALUES ('leon1', '21d5406f80688d627e24a19ffe1a891535227a04b1ad8dc8184e98505f190497', 'adefff1fca95ebff37d3a0b03ef951d2');

INSERT INTO usuarios (username, password_hash, salt) VALUES ('leon2', 'a3c7863f72cfd620dede0b88b2cf2355ac8afed6ab4d0309f75a1f95f9ee8686', '825c7e9fe4fad770568d11e9434795cb');
```

Si se hizo bien debería de salir [esto mismo](assets/db-created.png)

## Creación del Bucket, el VPC Gateway Endpoint y la Lambda Layer
#### Creación del bucket privado y sus CORS
1. Vamos a S3→Bucket y creamos un nuevo Bucket: `p3-s3-miguelandin`, con ACLs disabled, acceso público bloqueado, encriptación SSE-S3
2. Configuraoms el CORS del bucket poniendo en Permissions→CORS→Edit el siguiente JSON:
```json
[
    {
        "AllowedHeaders": ["*"],
        "AllowedMethods": ["PUT", "GET"],
        "AllowedOrigins": ["http://<TU_IP_PUBLICA_EC2>"],
        "ExposeHeaders": ["ETag"],
        "MaxAgeSeconds": 3000
    }
]
```
3. Así debería de quedar la configuración en mi caso: [evidence](assets/CORS-conf.png)

#### Creación del VPC Gateway Endpoint para el S3
1. Vamos al servicio VPC y creamos un nuevo endpoint.
2. Le pondremos de nombre `p3-vpce-s3`.
3. Importante poner el servicio `com.amazonaws.us-east-1.s3` de tipo Gateway, no Interface.
4. Será de tipo AWS, con la VPC default, con todas las tablas de rutas y policy full access.
5. Si todo se hizo bien tendríamos tener [esto](assets/vpce-created.png)

#### Empaquetar la Lambda Layer desde el EC2
1. Empquetamos la librería `PyMySQL` y el certificado TLS de RDS en un zip con la estructura de carpetas exacta que pide AWS en sus Lambda para crear un Layer.
```bash
mkdir -p capa/python
pip3 install PyMySQL -t capa/python/
cp global-bundle.pem capa/python/
cd capa && zip -r ../p3-capa-pymysql.zip . && cd ..
```

2. Descargamos el zip creado en el EC2 con scp:
```bash
scp server:p3-capa-pymysql.zip ~/Downloads
```

3. Ahora vamos a AWS Lambda y creamos una capa con el zip descargado con el nombre `p3-layer-pymysql`

#### Creación de las 5 funciones Lambda
1. Vamos a functins y le damos a create event function: `p3-social-login`, `p3-social-validate-session`, `p3-social-upload-url`, `p3-social-create-post`, `p3-social-get-posts`.
2. Seleccionamos el layer que acabamos de crear en el paso anterior.
3. Le ponemos un timeot de 15 segundos a cada lambda.
4. Seleccionamos el VPC default y el grupo de seguridad anteriormente creado `p3-sg-lambda`.
5. Finalmente ponemos el código respectivo a cada lambda : [p3-social-login](assets/code/social_login.py), [p3-social-validate-session](assets/code/social_validate_session.py), [p3-social-upload-url](assets/code/social_upload_url.py), [p3-social-create-post](assets/code/social_create_post.py), [p3-social-get-posts](assets/code/social_get_post.py)
6. Ponemos las variables de entorno `DB_HOST`, `DB_USER`, `DB_PASSWORD`, `DB_NAME`, `BUCKET_NAME`. Como [aquí](assets/env-variables.png).
7. Ponemos la function URL con la ip del EC2 (se recomienda que sea una ip flexible).
8. Así ha quedado [evidencia](assets/lambdas.png).
9. Ejecutamos [este script](assets/code/test_lambdas.sh) (cambiando las urls) para probar que todo funcionó correctamente. Si salió bien, debería de salir un log como [este](assets/code/test_lambdas.log)

## Aplicación FRONT-END en el EC2
#### Creación de la página web con el apache2
1. Nos conectamos al EC2 `p3-ec2` por ssh para poner en `/var/www` los archivos `index.html`, `style.css` y `app.js`.
2. Creamos el `index.html` ejecutando el comando de [este archivo](docs/code/create_index.sh)
2. Creamos el `style.css` ejecutando el comando de [este archivo](docs/code/create_style.sh)
2. Creamos el `app.js` ejecutando el comando de [este archivo](docs/code/create_app.sh)

#### Comprobación:
1. Entreamos en la página web creada con la ip elástica del EC2 y nos debería de aparecer [esto]()
2. Si intentamos acceder a una imagen desde el bucket sin iniciar sesión nos saldrá 403: [evidencia](assets/access-not-granted.png)
3. Si intetamos hacer login cuatro veces sin éxito, los intentos serán bloqueados durante cinco minutos.
4. Si se intenta hacer un post con más de mil caracteres o un archivo demasiado grande, no se hará el post.
- Para ver todo el flujo mirar el video que está en el [release del repo](https://github.com/miguelandin/distributed-systems/releases/download/assignment3-video/demo.mp4).
