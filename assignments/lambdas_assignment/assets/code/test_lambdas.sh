#!/usr/bin/env bash
set -u

# ==============================================================================
# CONFIGURACIÓN: Pega aquí tus 5 Function URLs (con o sin barra final)
# ==============================================================================
URL_LOGIN="https://fvnh4fh3agsq2a5h4fcqb4r4k40bdusf.lambda-url.us-east-1.on.aws/"
URL_VALIDATE="https://baqko4ywggz6ccfzlfpgwctmwy0raddx.lambda-url.us-east-1.on.aws/"
URL_UPLOAD="https://rjksr7byiwlx7wd34dyay3m5ym0kmpzj.lambda-url.us-east-1.on.aws/"
URL_CREATE="https://iafxdpipxxuauh3jxw3tsjshjy0yyxir.lambda-url.us-east-1.on.aws/"
URL_GET="https://nsbbg5xkm5l3mngma2y2mv65qq0wjtqp.lambda-url.us-east-1.on.aws/"

# Quitar barra final si la hubiera
URL_LOGIN="${URL_LOGIN%/}"
URL_VALIDATE="${URL_VALIDATE%/}"
URL_UPLOAD="${URL_UPLOAD%/}"
URL_CREATE="${URL_CREATE%/}"
URL_GET="${URL_GET%/}"

echo "=========================================================="
echo "  BATERÍA DE PRUEBAS BACKEND - PRÁCTICA 3 (OPCIÓN B)"
echo "=========================================================="

# 1. Login correcto con leon1
echo -e "\n[1/8] Probando login correcto (leon1)..."
RES_LOGIN=$(curl -s -w "\n%{http_code}" -X POST "$URL_LOGIN" \
  -H "Content-Type: application/json" \
  -d '{"username":"leon1","password":"PassLeon1!"}')
CODE_LOGIN=$(echo "$RES_LOGIN" | tail -n1)
BODY_LOGIN=$(echo "$RES_LOGIN" | sed '$d')
echo "HTTP $CODE_LOGIN -> $BODY_LOGIN"

TOKEN=$(python3 -c 'import sys, json; print(json.loads(sys.argv[1]).get("token",""))' "$BODY_LOGIN" 2>/dev/null)
if [ "$CODE_LOGIN" != "200" ] || [ -z "$TOKEN" ]; then
  echo "❌ ERROR CRÍTICO: No se pudo iniciar sesión con leon1. Revisa CloudWatch Logs."
  exit 1
fi
echo "✅ Token obtenido correctamente."

# 2. Validar sesión (token válido e inválido)
echo -e "\n[2/8] Validando sesión con token real y token falso..."
CODE_VAL_OK=$(curl -s -o /dev/null -w "%{http_code}" -H "Authorization: Bearer $TOKEN" "$URL_VALIDATE")
CODE_VAL_BAD=$(curl -s -o /dev/null -w "%{http_code}" -H "Authorization: Bearer token_inventado_123" "$URL_VALIDATE")
echo "Token válido: HTTP $CODE_VAL_OK (esperado 200) | Token falso: HTTP $CODE_VAL_BAD (esperado 401)"

# 3. Solicitar URL prefirmada de subida
echo -e "\n[3/8] Solicitando URL prefirmada PUT para imagen JPEG..."
RES_UP=$(curl -s -w "\n%{http_code}" -X POST "$URL_UPLOAD" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"content_type":"image/jpeg","size":1024}')
CODE_UP=$(echo "$RES_UP" | tail -n1)
BODY_UP=$(echo "$RES_UP" | sed '$d')
echo "HTTP $CODE_UP"

UPLOAD_URL=$(python3 -c 'import sys, json; print(json.loads(sys.argv[1]).get("upload_url",""))' "$BODY_UP" 2>/dev/null)
S3_KEY=$(python3 -c 'import sys, json; print(json.loads(sys.argv[1]).get("s3_key",""))' "$BODY_UP" 2>/dev/null)
echo "Clave S3 asignada: $S3_KEY"

# 4. Subir archivo directamente a S3 con PUT
echo -e "\n[4/8] Subiendo archivo de prueba directo a S3..."
echo "contenido_de_prueba_p3" > /tmp/prueba_p3.jpg
CODE_S3_PUT=$(curl -s -o /dev/null -w "%{http_code}" -X PUT \
  -H "Content-Type: image/jpeg" \
  --upload-file /tmp/prueba_p3.jpg "$UPLOAD_URL")
rm -f /tmp/prueba_p3.jpg
echo "Subida PUT a S3: HTTP $CODE_S3_PUT (esperado 200)"

# 5. Crear publicación en RDS (y probar rechazo de clave ajena)
echo -e "\n[5/8] Creando publicación en RDS y probando seguridad de prefijo..."
RES_POST=$(curl -s -w "\n%{http_code}" -X POST "$URL_CREATE" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d "{\"texto\":\"Post de prueba automatizado desde Bash\",\"s3_key\":\"$S3_KEY\"}")
CODE_POST=$(echo "$RES_POST" | tail -n1)
BODY_POST=$(echo "$RES_POST" | sed '$d')
echo "Crear post propio: HTTP $CODE_POST -> $BODY_POST (esperado 201)"

CODE_FORBIDDEN=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$URL_CREATE" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"texto":"Intento ajeno","s3_key":"uploads/2/ajeno.jpg"}')
echo "Intentar adjuntar clave de otro usuario: HTTP $CODE_FORBIDDEN (esperado 403)"

# 6. Listar publicaciones y verificar acceso privado vs prefirmado en S3
echo -e "\n[6/8] Listando publicaciones de leon1 y verificando URL prefirmada GET..."
RES_GET=$(curl -s -w "\n%{http_code}" -H "Authorization: Bearer $TOKEN" "$URL_GET")
CODE_GET=$(echo "$RES_GET" | tail -n1)
BODY_GET=$(echo "$RES_GET" | sed '$d')
echo "Listar posts: HTTP $CODE_GET (esperado 200)"

MEDIA_URL=$(python3 -c 'import sys, json; posts=json.loads(sys.argv[1]).get("publicaciones",[]); print(posts[0].get("media_url","") if posts else "")' "$BODY_GET" 2>/dev/null)
if [ -n "$MEDIA_URL" ]; then
  CODE_S3_GET=$(curl -s -o /dev/null -w "%{http_code}" "$MEDIA_URL")
  RAW_S3_URL="${MEDIA_URL%%\?*}"
  CODE_S3_RAW=$(curl -s -o /dev/null -w "%{http_code}" "$RAW_S3_URL")
  echo "Descarga S3 con URL prefirmada: HTTP $CODE_S3_GET (esperado 200)"
  echo "Acceso directo S3 sin firmar:   HTTP $CODE_S3_RAW (esperado 403)"
fi

# 7. Comprobar aislamiento con leon2
echo -e "\n[7/8] Comprobando aislamiento entre usuarios (leon2 no debe ver posts de leon1)..."
BODY_L2=$(curl -s -X POST "$URL_LOGIN" -H "Content-Type: application/json" -d '{"username":"leon2","password":"PassLeon2!"}')
TOKEN_L2=$(python3 -c 'import sys, json; print(json.loads(sys.argv[1]).get("token",""))' "$BODY_L2" 2>/dev/null)
POSTS_L2=$(curl -s -H "Authorization: Bearer $TOKEN_L2" "$URL_GET")
COUNT_L2=$(python3 -c 'import sys, json; print(len(json.loads(sys.argv[1]).get("publicaciones",[])))' "$POSTS_L2" 2>/dev/null)
echo "Publicaciones visibles para leon2: $COUNT_L2 (esperado 0)"

# 8. Comprobar bloqueo temporal tras 3 intentos fallidos (sobre leon2)
echo -e "\n[8/8] Probando bloqueo de 5 min tras 3 fallos seguidos en leon2..."
for i in 1 2 3; do
  C=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$URL_LOGIN" -H "Content-Type: application/json" -d '{"username":"leon2","password":"ClaveIncorrecta"}')
  echo "  Intento fallido $i: HTTP $C (esperado 401)"
done
C_LOCK=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$URL_LOGIN" -H "Content-Type: application/json" -d '{"username":"leon2","password":"PassLeon2!"}')
echo "  4º intento (incluso con clave correcta): HTTP $C_LOCK (esperado 429)"

echo -e "\n=========================================================="
echo "  PRUEBAS FINALIZADAS"
echo "=========================================================="
