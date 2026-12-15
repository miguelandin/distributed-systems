import json, os, hashlib, uuid
from datetime import datetime, timezone
import boto3
from botocore.config import Config
import pymysql

s3 = boto3.client("s3", config=Config(signature_version="s3v4"))
BUCKET = os.environ["BUCKET_NAME"]

TIPOS_PERMITIDOS = {
    "image/jpeg": ("jpg", 10 * 1024 * 1024),
    "image/png":  ("png", 10 * 1024 * 1024),
    "image/webp": ("webp", 10 * 1024 * 1024),
    "video/mp4":  ("mp4", 50 * 1024 * 1024),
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

    content_type = body.get("content_type", "")
    size = body.get("size", 0)

    if content_type not in TIPOS_PERMITIDOS:
        return resp(400, {"error": "Tipo de archivo no permitido"})
    ext, max_size = TIPOS_PERMITIDOS[content_type]
    if not isinstance(size, int) or size <= 0 or size > max_size:
        return resp(400, {"error": "Tamaño de archivo excede el límite permitido"})

    try:
        with conectar() as conn:
            with conn.cursor() as cur:
                user_id = validar_usuario(event, cur)
                if not user_id:
                    return resp(401, {"error": "No autorizado"})

        key = f"uploads/{user_id}/{uuid.uuid4().hex}.{ext}"
        url = s3.generate_presigned_url(
            "put_object",
            Params={"Bucket": BUCKET, "Key": key, "ContentType": content_type},
            ExpiresIn=180
        )
        return resp(200, {"upload_url": url, "s3_key": key})
    except Exception as e:
        return resp(500, {"error": str(e)})
