#!/usr/bin/env bash
# E2E: wachtwoord-reset via 6-cijferige code + e-mailbinding (API.md §3, v0.1.8).
#
# OS-agnostisch: alleen bash + curl + docker — draait op Linux, macOS en
# Windows (Git Bash / WSL) zolang de dev-stack draait
# (`cd infra && docker compose up -d`). Geen PowerShell, geen Python,
# geen jq; de Mailpit-container wordt op naam opgezocht via compose
# (geen hardcoded container-naam).
#
# Flow:
#   1. register user A + request → reset-mail met code (aankomst wachten)
#   2. code uit de Mailpit-DB (detail-API is niet betrouwbaar op alle
#      versies) → verify-code {email, code} → 200 + gemitte token
#   3. confirm met token → 204; hergebruik → 409
#   4. login: oud wachtwoord 401, nieuw wachtwoord 200
#   5. E-mailbinding: verse code van A + adres van B → 404 (zelfde als
#      onbekende code — géén leak van welk deel faalde)
#   6. confirm zonder token → 400 VALIDATION_ERROR
#
# Variabelen (optioneel): KITCHENSYS_BASE (default http://localhost:8080).

set -eo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="${KITCHENSYS_BASE:-http://localhost:8080}"
COMPOSE_FILE="$ROOT/infra/docker-compose.yml"

EMAIL="e2e-$(date +%s)-$$@voorbeeld.be"
OLD_PW='oudeWachtwoord1'
NEW_PW='nieuweWachtwoord1'

# Mailpit-container id (lege string = compose onbereikbaar; code-extractie
# faalt dan expliciet). 'mailpit' = de service-naam in de compose-file.
MAILPIT_CID="$(docker compose -f "$COMPOSE_FILE" ps -q mailpit 2>/dev/null || true)"

fail() { printf 'FOUT: %s\n' "$*" >&2; exit 1; }

# ── HTTP-helper ────────────────────────────────────────────────────────
# http <METHOD> <PATH> [json-body] — zet de globale STATUS en BODY.
http() {
  local method="$1" path="$2" body="${3:-}"
  local out
  if [ -n "$body" ]; then
    out="$(curl -s -X "$method" -H 'Content-Type: application/json' \
      -w $'\n%{http_code}' --data "$body" "$BASE$path")"
  else
    out="$(curl -s -X "$method" -w $'\n%{http_code}' "$BASE$path")"
  fi
  STATUS="${out##*$'\n'}"
  BODY="${out%$'\n'*}"
}

# check <beschrijving> <verwachte-status> — faalt de run bij een mismatch.
check() {
  local desc="$1" expected="$2"
  if [ "$STATUS" != "$expected" ]; then
    printf 'FOUT: %s — verwacht %s, kreeg %s\n  body: %s\n' \
      "$desc" "$expected" "$STATUS" "$BODY" >&2
    exit 1
  fi
  printf '  %s — %s\n' "$STATUS" "$desc"
}

# ── Mailpit: reset-code uit de DB (detail-API levert "File not found") ─
# De pipeline gaat via STDIN naar `sh -s` (geen sh -c): zo ontbreekt elke
# host-shell/PowerShell quoting-layer en werkt het identiek op Linux,
# macOS en Windows (Git Bash / WSL). De prefix-stripping gebeurt op de
# host.
mailpit_all_codes() {
  [ -n "$MAILPIT_CID" ] || return 0
  printf '%s\n' \
    'strings -n 20 /tmp/mailpit-*.db* 2>/dev/null | grep -oE "code in: [0-9]{6}"' \
    | docker exec -i "$MAILPIT_CID" sh -s 2>/dev/null \
    | tr -d '\r' | grep -oE '[0-9]{6}' || true
}

# wait_new_code [baseline...]: wacht tot een code in de DB staat die NIET
# in de baseline zit (= de verse mail van deze run) en geeft die terug.
wait_new_code() {
  local deadline=$(( $(date +%s) + 30 ))
  local cur c b fresh
  while [ "$(date +%s)" -lt "$deadline" ]; do
    cur="$(mailpit_all_codes)"
    for c in $cur; do
      fresh=1
      for b in "$@"; do
        if [ "$c" = "$b" ]; then fresh=0; break; fi
      done
      if [ "$fresh" -eq 1 ]; then printf '%s\n' "$c"; return 0; fi
    done
    sleep 0.5
  done
  fail "mailpit: na 30 s géén verse reset-code in de inbox gevonden"
}

# ── Stap 1–4: code-flow van user A ─────────────────────────────────────
printf '== register user A (%s)\n' "$EMAIL"
http POST /auth/register "{\"email\":\"$EMAIL\",\"password\":\"$OLD_PW\"}"
check "register" 200

BASELINE="$(mailpit_all_codes)"

printf '== request (reset-link + code)\n'
http POST /auth/password-reset/request "{\"email\":\"$EMAIL\"}"
check "request" 202

printf '== mailpit: verse code uit de DB (wacht op aankomst)\n'
CODE="$(wait_new_code $BASELINE)"
printf '  code in de e-mail = %s\n' "$CODE"

printf '== verify-code {email, code} (verwacht 200 + gemitte token)\n'
http POST /auth/password-reset/verify-code "{\"email\":\"$EMAIL\",\"code\":\"$CODE\"}"
check "verify-code" 200
TOKEN="$(printf '%s' "$BODY" | sed -n 's/.*"token":"\([^"]*\)".*/\1/p')"
[ -n "$TOKEN" ] || fail "verify-code gaf géén token: $BODY"

printf '== status van de gemitte token (verwacht 204 — bug-regressie)\n'
http GET "/auth/password-reset/$TOKEN/status"
check "status (gemitte token)" 204

printf '== confirm met de gemitte token (verwacht 204)\n'
http POST /auth/password-reset/confirm "{\"token\":\"$TOKEN\",\"newPassword\":\"$NEW_PW\"}"
check "confirm" 204

printf '== 2e confirm met dezelfde token (verwacht 409 al gebruikt)\n'
http POST /auth/password-reset/confirm "{\"token\":\"$TOKEN\",\"newPassword\":\"anderWachtwoord1\"}"
check "hergebruik token" 409

printf '== login met oud wachtwoord (verwacht 401)\n'
http POST /auth/login "{\"email\":\"$EMAIL\",\"password\":\"$OLD_PW\"}"
check "oud wachtwoord dood" 401

printf '== login met nieuw wachtwoord (verwacht 200)\n'
http POST /auth/login "{\"email\":\"$EMAIL\",\"password\":\"$NEW_PW\"}"
check "nieuw wachtwoord actief" 200

# ── Stap 5: e-mailbinding — code van A mag níet met adres van B ────────
EMAIL_B="e2e-b-$(date +%s)-$$@voorbeeld.be"
printf '== register user B (%s)\n' "$EMAIL_B"
http POST /auth/register "{\"email\":\"$EMAIL_B\",\"password\":\"$OLD_PW\"}"
check "register B" 200

printf '== request voor user A (verse code)\n'
BASELINE2="$(mailpit_all_codes)"
http POST /auth/password-reset/request "{\"email\":\"$EMAIL\"}"
check "request A (2e)" 202
CODE_A="$(wait_new_code $BASELINE2)"
printf '  verse code A = %s\n' "$CODE_A"

printf '== verify-code: code van A + adres van B (verwacht 404 — e-mailbinding)\n'
http POST /auth/password-reset/verify-code "{\"email\":\"$EMAIL_B\",\"code\":\"$CODE_A\"}"
check "code A + adres B" 404

printf '== verify-code: onbekende code + adres van B (verwacht 404)\n'
http POST /auth/password-reset/verify-code "{\"email\":\"$EMAIL_B\",\"code\":\"000000\"}"
check "onbekende code" 404

# ── Stap 6: validatie ──────────────────────────────────────────────────
printf '== confirm zonder token (verwacht 400)\n'
http POST /auth/password-reset/confirm "{\"newPassword\":\"$NEW_PW\"}"
check "confirm zonder token" 400

printf '\nE2E OK — alle stappen groen (API.md §3 v0.1.8).\n'
