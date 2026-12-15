import json, os, hashlib
from datetime import datetime, timezone
import pymysql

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

def extraer_token(event):
    headers = {k.lower(): v for k, v in (event.get("headers") or {}).items()}
    auth = headers.get("authorization", "")
    if auth.startswith("Bearer "):
        return auth[7:].strip()
    return (event.get("queryStringParameters") or {}).get("token", "").strip()

def lambda_handler(event, context):
    token = extraer_token(event)
    if not token:
        return resp(401, {"error": "Token ausente"})

    token_hash = hashlib.sha256(token.encode()).hexdigest()
    ahora = datetime.now(timezone.utc).replace(tzinfo=None)

    try:
        with conectar() as conn:
            with conn.cursor() as cur:
                cur.execute("""
                    SELECT s.usuario_id, s.expira_en, s.revocado, u.username
                    FROM sesiones s JOIN usuarios u ON s.usuario_id = u.id
                    WHERE s.token_hash = %s
                """, (token_hash,))
                sesion = cur.fetchone()
                if not sesion or sesion["revocado"] or sesion["expira_en"] <= ahora:
                    return resp(401, {"error": "Sesión inválida o caducada"})

                return resp(200, {"valida": True, "username": sesion["username"]})
    except Exception as e:
        return resp(500, {"error": str(e)})
