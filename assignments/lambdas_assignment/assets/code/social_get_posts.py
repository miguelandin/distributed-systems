import json, os, hashlib
from datetime import datetime, timezone
import boto3
from botocore.config import Config
import pymysql

s3 = boto3.client("s3", config=Config(signature_version="s3v4"))
BUCKET = os.environ["BUCKET_NAME"]

def conectar():
    return pymysql.connect(
        host=os.environ["DB_HOST"], port=3306,
        user=os.environ["DB_USER"], password=os.environ["DB_PASSWORD"],
        database=os.environ["DB_NAME"], connect_timeout=5,
        cursorclass=pymysql.cursors.DictCursor,
        ssl_ca="/opt/python/global-bundle.pem",
        ssl_verify_cert=True, ssl_verify_identity=True
    )

def resp(code, data):
    return {"statusCode": code, "headers": {"Content-Type": "application/json"}, "body": json.dumps(data)}

def validar_usuario(event, cur):
    headers = {k.lower(): v for k, v in (event.get("headers") or {}).items()}
    auth = headers.get("authorization", "")
    token = auth[7:].strip() if auth.startswith("Bearer ") else ""
    if not token:
        return None
    token_hash = hashlib.sha256(token.encode()).hexdigest()
    ahora = datetime.now(timezone.utc).replace(tzinfo=None)
    cur.execute("SELECT usuario_id FROM sesiones WHERE token_hash = %s AND revocado = FALSE AND expira_en > %s", (token_hash, ahora))
    row = cur.fetchone()
    return row["usuario_id"] if row else None

def lambda_handler(event, context):
    try:
        with conectar() as conn:
            with conn.cursor() as cur:
                user_id = validar_usuario(event, cur)
                if not user_id:
                    return resp(401, {"error": "No autorizado"})

                cur.execute("""
                    SELECT id, texto, s3_key, tipo_media, DATE_FORMAT(fecha, '%%Y-%%m-%%d %%H:%%i:%%s') AS fecha
                    FROM publicaciones
                    WHERE usuario_id = %s
                    ORDER BY fecha DESC, id DESC
                """, (user_id,))
                posts = cur.fetchall()

                for p in posts:
                    if p["s3_key"]:
                        p["media_url"] = s3.generate_presigned_url(
                            "get_object",
                            Params={"Bucket": BUCKET, "Key": p["s3_key"]},
                            ExpiresIn=300
                        )
                    else:
                        p["media_url"] = None

                return resp(200, {"publicaciones": posts})
    except Exception as e:
        return resp(500, {"error": str(e)})
