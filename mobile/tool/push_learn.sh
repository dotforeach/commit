#!/usr/bin/env bash
# Publica el contenido de Aprende sin desplegar.
#   1) Baja el actual:  curl -s https://api-commit.dotforeach.com/api/learn/content > learn.json
#   2) Edítalo (artículos, quizzes, consejos).
#   3) Súbelo:          ADMIN_TOKEN=... ./push_learn.sh learn.json [https://api-commit.dotforeach.com]
# El servidor valida el documento completo (referencias cruzadas incluidas) y responde 400 si algo no cuadra.
# La app lo recoge sola la próxima vez que abra Aprende (caché de 5 minutos).
set -euo pipefail
file="${1:?uso: push_learn.sh learn.json [url-api]}"
api="${2:-https://api-commit.dotforeach.com}"
: "${ADMIN_TOKEN:?define ADMIN_TOKEN}"
curl -fsS -X PUT "$api/api/admin/learn/content" -H "content-type: application/json" -H "x-admin-token: $ADMIN_TOKEN" --data-binary "@$file"
echo
