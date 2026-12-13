#!/usr/bin/env bash
# E2E: geboortedatum-contract (API.md §3) via de gateway (Feature 22/23).
# Register → login → household → PATCH /auth/me birthDate (set / bad-format / clear).
# Draaien:  bash scripts/e2e-birthdate.sh
set -u
G=http://localhost:8080
TS=$(date +%s)
EMAIL="e2e.birthday.${TS}@test.be"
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

ACC=''

say "1. Register ($EMAIL)"
call POST /auth/register "{\"email\":\"$EMAIL\",\"password\":\"wachtwoord123\"}"
# AuthController.register: plain @PostMapping zonder status-annotatie → 200
# (API.md §3 schrijft géén 201 voor).
check "register → 200" "200" "$R_CODE"
[ "$R_CODE" = "409" ] && { echo "   (409: adres bestaat al)"; exit 1; }

say "2. Login"
call POST /auth/login "{\"email\":\"$EMAIL\",\"password\":\"wachtwoord123\"}"
check "login → 200" "200" "$R_CODE"
ACC=$(json "$R_BODY" "d['accessToken']")
[ -n "$ACC" ] && echo "   access-token: ${ACC:0:25}…" || echo "   (geen token)"

say "3. Huishouden aanmaken (0 huishoudens na register)"
call POST /auth/households '{"name":"E2E test"}' "$ACC"
check "households → 200" "200" "$R_CODE"
ACC=$(json "$R_BODY" "d['accessToken']")
HH=$(json "$R_BODY" "d['households'][0]['householdId']")
echo "   household: $HH"

say "4. GET /auth/me → birthDate nog null"
call GET /auth/me '' "$ACC"
check "GET /auth/me → 200" "200" "$R_CODE"
check "birthDate null" "None" "$(json "$R_BODY" "d.get('birthDate')")"

say "5. PATCH birthDate=1990-05-20 (geldige ISO-datum)"
call PATCH /auth/me '{"birthDate":"1990-05-20"}' "$ACC"
check "PATCH → 200" "200" "$R_CODE"
call GET /auth/me '' "$ACC"
check "GET /auth/me birthDate=1990-05-20" "1990-05-20" "$(json "$R_BODY" "d.get('birthDate')")"

say "6. PATCH birthDate=1987-03-20T00:00:00.000 (full datetime — oud-frontend-format) → verwachting 400"
call PATCH /auth/me '{"birthDate":"1987-03-20T00:00:00.000"}' "$ACC"
check "full-datetime → 400" "400" "$R_CODE"
check "code VALIDATION_ERROR" "VALIDATION_ERROR" "$(json "$R_BODY" "d.get('code')")"
call GET /auth/me '' "$ACC"
check "waarde ongewijzigd na 400" "1990-05-20" "$(json "$R_BODY" "d.get('birthDate')")"

say "7. PATCH birthDate=\"\" (wissen)"
call PATCH /auth/me '{"birthDate":""}' "$ACC"
check "clear → 200" "200" "$R_CODE"
call GET /auth/me '' "$ACC"
check "GET /auth/me birthDate=null" "None" "$(json "$R_BODY" "d.get('birthDate')")"

say "8. Allergen-masterlist via gateway (regressie Feature 21)"
call GET /recipes/allergens '' "$ACC"
check "GET /recipes/allergens → 200" "200" "$R_CODE"
check "14 allergenen" "14" "$(json "$R_BODY" "len(d)")"

printf '\n──────────\nE2E birthDate: %d slaagde, %d faalde\n' "$PASS" "$FAIL"
[ "$FAIL" = "0" ]
