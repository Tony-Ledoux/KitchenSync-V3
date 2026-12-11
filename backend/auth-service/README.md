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
| `MAIL_HOST` / `MAIL_PORT` | `localhost` / `1025` | SMTP (Mailpit) |
| `INVITE_BASE_URL` | `http://localhost:3000` | Base-URL in uitnodigingslinks |
| `INVITATION_TTL` | `PT72H` | Levensduur uitnodiging |
| `CASCADE_BASE_URLS` | — | Base-URL's zusterservices voor cascade-delete (bijv. `http://localhost:8082`) |

## Secrets

De **private** JWT-key leeft uitsluitend in deze service. De gateway en de overige
services krijgen alleen de **publieke** key (signature-verificatie). Geen secrets in
de repo: `infra/keys/` is git-ge-ignored, `java scripts/GenerateKeys.java` genereert de paar.
