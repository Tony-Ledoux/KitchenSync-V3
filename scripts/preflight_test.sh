#!/usr/bin/env bash
# CORS-preflight simulatie van de browser voor POST /ai/generate-recipe
# (de exacte request-headers die de app nu stuurt: Authorization,
# X-Refresh-Token, Content-Type, X-Request-Id).
set -uo pipefail
curl.exe -sS -i -X OPTIONS http://localhost:8080/ai/generate-recipe \
  -H "Origin: http://localhost:3000" \
  -H "Access-Control-Request-Method: POST" \
  -H "Access-Control-Request-Headers: authorization,content-type,x-refresh-token,x-request-id"
