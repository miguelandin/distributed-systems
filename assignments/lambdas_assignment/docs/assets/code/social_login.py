import json, os, hashlib, hmac, secrets
from datetime import datetime, timedelta, timezone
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

def lambda_handler(event, context):
    try:
        body = json.loads(event.get("body") or "{}")
    except json.JSONDecodeError:
        return resp(400, {"error": "JSON inválido"})

    username = (body.get("username") or "").strip()
    password = body.get("password") or ""
    if not username or not password:
        return resp(400, {"error": "Faltan credenciales"})

    ahora = datetime.now(timezone.utc).replace(tzinfo=None)

    try:
        with conectar() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT * FROM usuarios WHERE username = %s", (username,))
                user = cur.fetchone()
                if not user:
                    return resp(401, {"error": "Credenciales incorrectas"})

                if user["bloqueado_hasta"] and user["bloqueado_hasta"] > ahora:
                    return resp(429, {"error": "Cuenta bloqueada temporalmente (5 min). Inténtalo más tarde."})

                salt = bytes.fromhex(user["salt"])
                dk = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, 100000).hex()

                if not hmac.compare_digest(dk, user["password_hash"]):
                    intentos = user["intentos_fallidos"] + 1
                    bloqueo = ahora + timedelta(minutes=5) if intentos >= 3 else None
                    if intentos >= 3:
                        intentos = 0
                    cur.execute(
                        "UPDATE usuarios SET intentos_fallidos = %s, bloqueado_hasta = %s WHERE id = %s",
                        (intentos, bloqueo, user["id"])
                    )
                    conn.commit()
                    return resp(401, {"error": "Credenciales incorrectas"})

                # Login correcto: resetear intentos y crear token de 1 hora
                cur.execute("UPDATE usuarios SET intentos_fallidos = 0, bloqueado_hasta = NULL WHERE id = %s", (user["id"],))
                token = secrets.token_urlsafe(32)
                token_hash = hashlib.sha256(token.encode()).hexdigest()
                expira = ahora + timedelta(hours=1)

                cur.execute(
                    "INSERT INTO sesiones (usuario_id, token_hash, expira_en) VALUES (%s, %s, %s)",
                    (user["id"], token_hash, expira)
                )
                conn.commit()
                return resp(200, {"token": token, "username": user["username"]})
    except Exception as e:
        return resp(500, {"error": str(e)})
