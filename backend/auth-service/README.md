# auth-service

Identiteit & tenancy. Beheert gebruikers, huishoudens (tenants), lidmaatschap
(M:N), gezamenlijke kindprofielen, e-mailuitnodigingen en de JWT-issue
(**RS256** access + **roterende** refresh-token met **reuse-detectie**).

Dit is het hart van de authorisatie: de gateway en de andere services bouwen op
de claims die hier worden uitgereikt.

## Endpoints (zie `docs/API.md` §3)

- `POST /auth/register` · `POST /auth/login` · `POST /auth/logout`
- `GET /auth/me` · `PATCH /auth/me` · `POST /auth/me/password`
- `GET/POST /auth/households` · `POST /auth/switch`
- `GET /auth/households/{id}/members` · `DELETE .../members/{userId}`
- `POST/GET /auth/households/{id}/invitations` · `DELETE .../invitations/{invId}`
- `DELETE /auth/households/{id}/members/{userId}`
- `POST /auth/households/{id}/transfer-owner` · `DELETE /auth/households/{id}`
- `POST /auth/invitations/accept`
- `POST /auth/password-reset/request` · `GET /auth/password-reset/{token}/status`
  · `POST /auth/password-reset/confirm` · `POST /auth/password-reset/verify-code`
  (publiek, v0.1.4: `request` = `{email}` → altijd `202` (anti-lek) + reset-mail
  met link `{BASE_URL}/reset-password/{token}` (TTL 1 u, SHA-256-hashes in de
  DB); `confirm` = `{token, newPassword}` → `204`, token = link-token óf
  gemitte code-token (v0.1.8), record eenmalig, **alle** refresh-sessies van
  de user ingetrokken; v0.1.5: `status` = read-only check → `204` geldig
  · 404/410/409 (v0.1.9: status herkent zowel link-token als gemitte code-token); v0.1.8: `verify-code` = `{email, code}` (code + e-mailadres
  samen; code van ander adres → zelfde 404) → `200` + gemitte token ·
  404/410/409 — de app toont een al-gebruikte/verlopen machtiging vóór invoer van het nieuwe
  wachtwoord)
- `GET/POST /auth/households/{id}/children` · `PATCH/DELETE .../children/{childId}`
- `POST /auth/refresh` — **intern** (alleen door de gateway aangeroepen)

## Bouwen & draaien

```bash
# tests (unit + Testcontainers)
mvn verify

# standalone met Postgres + Mailpit
docker compose up --build
```

| Onderdeel | Port |
|---|---|
| auth-service | 8081 |
| mail-service (SMTP-relay, §9) | 8087 (intern) |
| postgres (authdb) | 5432 (container) |
| mailpit SMTP / inbox | 1025 / 8025 |

## Variabelen

| Env | Default | Omschrijving |
|---|---|---|
| `DB_URL` / `DB_USER` / `DB_PASSWORD` | `jdbc:postgresql://localhost:15432/authdb` / `kitchensync` | Postgres |
| `JWT_PRIVATE_KEY_FILE` | — | PEM private key (RS256-signing) — **alleen** in deze service |
| `JWT_PRIVATE_KEY` | — | Alternatief: inline PEM-content |
| `ACCESS_TOKEN_TTL` | `PT15M` | Levensduur access token |
| `REFRESH_TOKEN_TTL` | `P7D` | Levensduur refresh token |
| `MAIL_BASE_URL` | `http://localhost:8087` | mail-service (SMTP-relay, §9) — auth-service doet zelf géén SMTP; in de stack `http://mail-service:8087` |
| `BASE_URL` | `http://localhost:3000` | Één gezamenlijke base-URL voor alle app-links in mails (uitnodigingslinks + resetmail-links `{BASE_URL}/reset-password/{token}`) — vervangt de oude `INVITE_BASE_URL` |
| `INVITATION_TTL` | `PT72H` | Levensduur uitnodiging |
| `RESET_TTL` | `PT1H` | Levensduur wachtwoord-reset token (v0.1.4) |
| `CASCADE_BASE_URLS` | — | Base-URL's zusterservices voor cascade-delete (bijv. `http://localhost:8082`) |

## Secrets

De **private** JWT-key leeft uitsluitend in deze service. De gateway en de overige
services krijgen alleen de **publieke** key (signature-verificatie). Geen secrets in
de repo: `infra/keys/` is git-ge-ignored, `java scripts/GenerateKeys.java` genereert de paar.
