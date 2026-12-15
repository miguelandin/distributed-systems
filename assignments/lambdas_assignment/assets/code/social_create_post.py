import json, os, hashlib
from datetime import datetime, timezone
import boto3
import pymysql

s3 = boto3.client("s3")
BUCKET = os.environ["BUCKET_NAME"]

LIMITES_MIME = {
    "image/jpeg": ("imagen", 10 * 1024 * 1024),
    "image/png":  ("imagen", 10 * 1024 * 1024),
    "image/webp": ("imagen", 10 * 1024 * 1024),
    "video/mp4":  ("video",  50 * 1024 * 1024),
}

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
        body = json.loads(event.get("body") or "{}")
    except json.JSONDecodeError:
        return resp(400, {"error": "JSON inválido"})

    texto = (body.get("texto") or "").strip()
    s3_key = (body.get("s3_key") or "").strip() or None

    if not texto or len(texto) > 1000:
        return resp(400, {"error": "El texto es obligatorio y no puede superar 1000 caracteres"})

    try:
        with conectar() as conn:
            with conn.cursor() as cur:
                user_id = validar_usuario(event, cur)
                if not user_id:
                    return resp(401, {"error": "No autorizado"})

                tipo_media = None
                if s3_key:
                    if not s3_key.startswith(f"uploads/{user_id}/"):
                        return resp(403, {"error": "El archivo no pertenece al usuario"})
                    try:
                        meta = s3.head_object(Bucket=BUCKET, Key=s3_key)
                    except Exception:
                        return resp(400, {"error": "El archivo no existe en S3"})

                    ctype = meta.get("ContentType", "")
                    csize = meta.get("ContentLength", 0)
                    if ctype not in LIMITES_MIME or csize > LIMITES_MIME[ctype][1]:
                        return resp(400, {"error": "Archivo inválido en tipo o tamaño"})
                    tipo_media = LIMITES_MIME[ctype][0]

                cur.execute(
                    "INSERT INTO publicaciones (usuario_id, texto, s3_key, tipo_media) VALUES (%s, %s, %s, %s)",
                    (user_id, texto, s3_key, tipo_media)
                )
                conn.commit()
                return resp(201, {"mensaje": "Publicación creada", "id": cur.lastrowid})
    except Exception as e:
        return resp(500, {"error": str(e)})
