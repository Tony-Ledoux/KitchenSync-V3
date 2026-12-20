# auth-service

[![Agent Readiness — Level 4 · 92%](https://img.shields.io/badge/Agent%20Readiness-Level%204--92%25-green)](https://github.com/kodustech/agent-readiness)

Identiteit & tenancy. Beheert gebruikers, huishoudens (tenants),
lidmaatschap (M:N), gezamenlijke kindprofielen (geen eigen login),
e-mailuitnodigingen en de JWT-issue (**RS256** access + **roterende**
refresh-token met **reuse-detectie**).

Dit is het hart van de authorisatie: de gateway en de andere services
bouwen op de claims die hier worden uitgereikt. E-mail gaat via de
mail-service (API.md §9) — deze service doet zelf géén SMTP en rendert
de templates uit `templates/mail/*` + `mail-templates.properties`.

## Endpoints (zie `docs/API.md` §3)

Accounts & sessies:

- `POST /auth/register` · `POST /auth/login` · `POST /auth/logout`
- `GET /auth/me` · `PATCH /auth/me` · `POST /auth/me/password`
- `GET/POST /auth/households` · `POST /auth/switch`
- `DELETE /auth/account` — eigen account definitief verwijderen (OWNER van
  een huishouden met andere leden → `409`; OWNER zonder andere leden →
  huishouden cascade-verwijderd)
- `POST /auth/refresh` — **intern** (alleen door de gateway aangeroepen)

Huishouden & lidmaatschap:

- `GET /auth/households/{id}/members` · `DELETE .../members/{userId}`
- `POST/GET /auth/households/{id}/invitations` · `DELETE .../invitations/{invId}`
- `POST /auth/households/{id}/transfer-owner` · `DELETE /auth/households/{id}`
- `POST /auth/invitations/accept` — **geauthenticeerd** (aanroeper uit
  `X-User-Id`), machtiging = link-token óf 6-cijferige code + e-mailadres;
  geen account-creatie, retour = login-payload
- `GET/POST /auth/households/{id}/children` · `PATCH/DELETE .../children/{childId}`

Wachtwoord vergeten (publiek, anti-lek: `request` altijd `202`):

- `POST /auth/password-reset/request` · `GET /auth/password-reset/{token}/status`
  · `POST /auth/password-reset/confirm` · `POST /auth/password-reset/verify-code`
  (link-token of gemitte code-token; TTL 1 u; SHA-256-hashes in de DB;
  succes trekt **alle** refresh-sessies van de user in)

E-mailadres wijzigen (uitsluitend via verificatie; `POST /auth/me/email-change`
is geauthenticeerd):

- `POST /auth/me/email-change` · `POST /auth/email-change/verify-code`
  · `POST /auth/email-change/confirm` · `GET /auth/email-change/{token}/status`

## Bouwen & draaien

```bash
bash scripts/run-mvn.sh auth-service verify   # unit + Testcontainers
docker compose up --build                     # standalone: Postgres + mail-service (relay) + Mailpit
```

| Onderdeel | Port |
|---|---|
| auth-service | 8081 |
| mail-service (SMTP-relay, §9) | 8087 (intern) |
| postgres (`authdb`) | 5432 (container; geen host-poort in de compose) |
| mailpit SMTP / inbox | 1025 / 8025 |

## Variabelen

| Env | Default | Omschrijving |
|---|---|---|
| `DB_URL` / `DB_USER` / `DB_PASSWORD` | `jdbc:postgresql://localhost:15432/authdb` / `kitchensync` | Postgres (in de compose `postgres:5432`) |
| `JWT_PRIVATE_KEY_FILE` | — | PEM private key (RS256-signing) — **alleen** in deze service |
| `JWT_PRIVATE_KEY` | — | Alternatief: inline PEM-content |
| `ACCESS_TOKEN_TTL` | `PT15M` | Levensduur access token |
| `REFRESH_TOKEN_TTL` | `P7D` | Levensduur refresh token |
| `MAIL_BASE_URL` | `http://localhost:8087` | mail-service (SMTP-relay, §9) — auth-service doet zelf géén SMTP; in de stack `http://mail-service:8087` |
| `BASE_URL` | `http://localhost:3000` | Één gezamenlijke base-URL voor alle app-links in mails |
| `INVITATION_TTL` | `PT72H` | Levensduur uitnodiging |
| `RESET_TTL` | `PT1H` | Levensduur wachtwoord-reset token |
| `EMAIL_CHANGE_TTL` | `PT1H` | Levensduur e-mailwijzigings-token |
| `CASCADE_BASE_URLS` | — | Base-URL's zusterservices voor cascade-delete (bijv. `http://localhost:8082`) |

## Secrets

De **private** JWT-key leeft uitsluitend in deze service. De gateway en de
overige services krijgen alleen de **publieke** key (signature-verificatie).
Geen secrets in de repo: `infra/keys/` is git-ge-ignored,
`java scripts/GenerateKeys.java` genereert de paar.


## Gebruik

Registreren en inloggen leveren een access-token + refresh-token op.
Daarna gaat alles via de gateway met dat token:

```bash
curl -X POST http://localhost:8080/auth/register \
  -H "Content-Type: application/json" \
  -d '{"email": "tony@example.com", "password": "wachtwoord123"}'

curl -X POST http://localhost:8080/auth/login \
  -H "Content-Type: application/json" \
  -d '{"email": "tony@example.com", "password": "wachtwoord123"}'

curl http://localhost:8080/auth/me \
  -H "Authorization: Bearer <access-token>"
```

## Bijdragen

Werk in een branch en open een pull request — `main`/`master` is een
protected branch; directe pushes zijn niet toegestaan en de CI
(lint + tests) moet groen zijn vóór merge. Volledige richtlijnen:
[`CONTRIBUTING.md`](CONTRIBUTING.md). Voor een wijziging geldt:
endpoint in `docs/API.md` + implementatie + tenancy-check + test.

## Agent Readiness

[![Agent Readiness — Level 4 · 92%](https://img.shields.io/badge/Agent%20Readiness-Level%204--92%25-green)](https://github.com/kodustech/agent-readiness)

Gemeten op **2026-12-20** met `@kodus/agent-readiness` (via `npx`), vanuit
deze service-map:

```bash
npx @kodus/agent-readiness . --no-web --format json
```

Met `--ai` (lokale LLM-router, model `muse-glimmer-1.5-30b`):
de 4 AI-criteria worden beoordeeld door het model; `bundle-analysis`
blijft onmogelijk voor Java. Resultaat: **level 4, 34/37 checks (92%)**,
nog 1 criterium tot level 5 (3/4).

| Pillar | Score |
|---|---|
| Style & Linting | 5/6 (83%) |
| Testing | 6/6 (100%) |
| Documentation | 7/8 (88%) |
| Dev Environment | 4/4 (100%) |
| CI/CD | 6/6 (100%) |
| Code Health | 1/2 (50%) |
| Security | 5/5 (100%) |

Let op: de meting gebeurt in **isolatie per service-map**. De repo-brede
CI (`.github/workflows/ci.yml`), `AGENTS.md` (AI-context) en de
test-infrastructuur leven op repo-root en worden hier dus niet gezien —
de score is een ondergrens voor de service als zelfstandige repo, geen
oordeling over de KitchenSync-stack als geheel.
