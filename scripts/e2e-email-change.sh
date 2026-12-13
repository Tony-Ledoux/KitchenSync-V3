#!/usr/bin/env bash
# E2E: e-mailadres wijzigen via verificatie (API.md §3, v0.1.13) via de gateway.
#
# Flow (patroon e2e-birthdate.sh, gateway :8080):
#   register → login → household →
#   request bestaand adres     → 409 CONFLICT ·
#   request eigen adres        → 400 VALIDATION_ERROR ·
#   request vrij adres         → 202 + message ·
#   verify-code onbekende code → 404 ·
#   verify-code juiste code    → 200 + token ·
#   status(token)              → 204 geldig ·
#   confirm(token)             → 204, e-mail gewijzigd (GET /auth/me) ·
#   dubbele confirm            → 409 CONFLICT ·
#   inloggen: oud adres → 401, nieuw adres → 200 (e-mail = login-identiteit).
#
# Code ophalen: via de **Mailpit-API** (http://localhost:8025/api/v1/messages)
# — de 6-cijferige code is bewust níet via de API te halen (lage entropie).
# De e-mail komt in Mailpit binnen (dev-omgeving, SMTP-relay → Mailpit).
#
# Níet geë2e'd (gedekt door EmailChangeFlowIntegrationTest):
#   - inroeping van alle refresh-sessies na confirm (de access-token blijft
#     geldig tot zijn TTL — niet waarneembaar via de gateway in één flow);
#   - verlopen tokens (410 GONE): TTL is te kort om e2e te houden.
#
# Draaien:  bash scripts/e2e-email-change.sh
set -u
G=http://localhost:8080
MAILPIT=http://localhost:8025
TS=$(date +%s)
A_EMAIL="e2e.email.${TS}@test.be"
B_EMAIL="e2e.emailtaken.${TS}@test.be"
C_EMAIL="e2e.emailnew.${TS}@test.be"
PW="wachtwoord123"
PASS=0
FAIL=0

say()   { printf '\n== %s\n' "$1"; }
ok()    { PASS=$((PASS+1)); printf '   ok   %s\n' "$1"; }
bad()   { FAIL=$((FAIL+1)); printf '   FAIL %s\n' "$1"; }
check() { # check <omschrijving> <verwacht> <actueel>
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (verwacht: $2, kreeg: $3)"; fi
}

# api <methode> <pad> [json-body] [bearer] → laatste regel = HTTP-code, daarboven body
api() {
  local method=$1 path=$2 body=${3:-} token=${4:-}
  local args=(-s -w $'\n%{http_code}' -X "$method" "$G$path" -H 'Content-Type: application/json')
  [ -n "$token" ] && args+=(-H "Authorization: Bearer $token")
  [ -n "$body" ] && args+=(-d "$body")
  curl "${args[@]}"
}

# call <methode> <pad> [body] [token] → zet R_BODY / R_CODE
call() {
  local out
  out=$(api "$@")
  R_CODE=$(tail -n1 <<<"$out")
  R_BODY=$(head -n -1 <<<"$out")
}

# json <json> <python-expr op d> → waarde; JSON-null → de tekst 'None';
# een niet-parsebare body → '<JSON-PARSE-FAIL>' (niet verwarren met null!)
json() {
  printf '%s' "$1" | python3 -c "
import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    print('<JSON-PARSE-FAIL>'); raise SystemExit
v = $2
print('None' if v is None else v)"
}

# mailpit_code <to-adres> → de 6-cijferige code uit de meest recente
# verificatie-e-mail aan dat adres. Mailpit-API (v1.35):
#   GET /api/v1/messages          → lijst (To = list van {Address, Name})
#   GET /api/v1/message/{ID}      → volledige message, m.m. 'Text' (plain-text body)
# Leeg = (nog) niet gevonden.
mailpit_code() {
  local to=$1
  python3 - "$to" "$MAILPIT" <<'PY'
import json, re, sys, urllib.request
to, mp = sys.argv[1].lower(), sys.argv[2]

def address(a):
    if isinstance(a, dict):
        return (a.get('Address') or a.get('address') or '').lower()
    return str(a).lower()

try:
    msgs = json.load(urllib.request.urlopen(mp + '/api/v1/messages?limit=50'))['messages']
except Exception:
    print(''); sys.exit(0)
cands = [m for m in msgs if to in [address(a) for a in (m.get('To') or [])]]
for m in cands:
    try:
        full = json.load(urllib.request.urlopen(mp + '/api/v1/message/' + m['ID']))
    except Exception:
        continue
    body = full.get('Text') or full.get('text') or ''
    match = re.search(r'\b(\d{6})\b', body)
    if match:
        print(match.group(1)); sys.exit(0)
print('')
PY
}

ACC=''

say "1. Register gebruiker A ($A_EMAIL)"
call POST /auth/register "{\"email\":\"$A_EMAIL\",\"password\":\"$PW\"}"
check "register A → 200" "200" "$R_CODE"
[ "$R_CODE" = "409" ] && { echo "   (409: adres bestaat al)"; exit 1; }

say "2. Login A"
call POST /auth/login "{\"email\":\"$A_EMAIL\",\"password\":\"$PW\"}"
check "login A → 200" "200" "$R_CODE"
ACC=$(json "$R_BODY" "d['accessToken']")

say "3. Huishouden aanmaken"
call POST /auth/households '{"name":"E2E email-change"}' "$ACC"
check "households → 200" "200" "$R_CODE"
ACC=$(json "$R_BODY" "d['accessToken']")

say "4. Register gebruiker B — een 'al in gebruik' adres ($B_EMAIL)"
call POST /auth/register "{\"email\":\"$B_EMAIL\",\"password\":\"$PW\"}"
check "register B → 200" "200" "$R_CODE"

say "5. Request → adres al in gebruik (adres van B) → 409 CONFLICT"
call POST /auth/me/email-change "{\"newEmail\":\"$B_EMAIL\"}" "$ACC"
check "request bestaand adres → 409" "409" "$R_CODE"
check "code CONFLICT" "CONFLICT" "$(json "$R_BODY" "d.get('code')")"

say "6. Request → eigen adres → 400 VALIDATION_ERROR"
call POST /auth/me/email-change "{\"newEmail\":\"$A_EMAIL\"}" "$ACC"
check "request eigen adres → 400" "400" "$R_CODE"
check "code VALIDATION_ERROR" "VALIDATION_ERROR" "$(json "$R_BODY" "d.get('code')")"

say "7. Request → vrij adres ($C_EMAIL) → 202 + message"
call POST /auth/me/email-change "{\"newEmail\":\"$C_EMAIL\"}" "$ACC"
check "request vrij adres → 202" "202" "$R_CODE"
MSG=$(json "$R_BODY" "d.get('message')")
case "$MSG" in
  *"verificatie"*|*"Verificatie"*) ok "message aanwezig: $MSG";;
  *) bad "message ontbreekt of verassend: $MSG";;
esac

say "8. Wachten op de verificatie-e-mail in Mailpit ($C_EMAIL)"
CODE=''
for i in $(seq 1 20); do
  CODE=$(mailpit_code "$C_EMAIL")
  [ -n "$CODE" ] && break
  sleep 1
done
if [ -z "$CODE" ]; then
  bad "geen code gevonden in Mailpit na 20 s (is Mailpit :8025 up?)"
  printf '\n──────────\nE2E email-change: %d slaagde, %d faalde\n' "$PASS" "$FAIL"
  exit 1
fi
ok "code uit Mailpit: $CODE"

say "9. verify-code met onbekende code → 404"
call POST /auth/email-change/verify-code "{\"newEmail\":\"$C_EMAIL\",\"code\":\"000000\"}"
check "onbekende code → 404" "404" "$R_CODE"
check "code RESOURCE_NOT_FOUND" "RESOURCE_NOT_FOUND" "$(json "$R_BODY" "d.get('code')")"

say "10. verify-code met de juiste code → 200 + token"
call POST /auth/email-change/verify-code "{\"newEmail\":\"$C_EMAIL\",\"code\":\"$CODE\"}"
check "juiste code → 200" "200" "$R_CODE"
TOKEN=$(json "$R_BODY" "d.get('token')")
[ -n "$TOKEN" ] && [ "$TOKEN" != "None" ] && ok "token: ${TOKEN:0:20}…" || bad "geen token in het antwoord"

say "11. GET status(token) → 204 (geldig, read-only)"
call GET "/auth/email-change/$TOKEN/status"
check "status → 204" "204" "$R_CODE"

say "12. confirm(token) → 204"
call POST /auth/email-change/confirm "{\"token\":\"$TOKEN\"}"
check "confirm → 204" "204" "$R_CODE"

say "13. GET /auth/me (oude access-token) → e-mail gewijzigd"
call GET /auth/me '' "$ACC"
check "GET /auth/me → 200" "200" "$R_CODE"
check "email = $C_EMAIL" "$C_EMAIL" "$(json "$R_BODY" "d.get('email')")"

say "14. Dubbele confirm → 409 CONFLICT (record al gebruikt)"
call POST /auth/email-change/confirm "{\"token\":\"$TOKEN\"}"
check "dubbele confirm → 409" "409" "$R_CODE"
check "code CONFLICT" "CONFLICT" "$(json "$R_BODY" "d.get('code')")"

say "15. E-mail = login-identiteit"
call POST /auth/login "{\"email\":\"$A_EMAIL\",\"password\":\"$PW\"}"
check "login oude e-mail → 401" "401" "$R_CODE"
call POST /auth/login "{\"email\":\"$C_EMAIL\",\"password\":\"$PW\"}"
check "login nieuwe e-mail → 200" "200" "$R_CODE"

printf '\n──────────\nE2E email-change: %d slaagde, %d faalde\n' "$PASS" "$FAIL"
[ "$FAIL" = "0" ]
