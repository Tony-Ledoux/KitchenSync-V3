# mail-service

[![Agent Readiness — Level 5 · 95%](https://img.shields.io/badge/Agent%20Readiness-Level%205--95%25-brightgreen)](https://github.com/kodustech/agent-readiness)

E-mail-relay: de **enige SMTP-verbinding** in de stack. Elke service mailt
via `POST /mail/send` met afgemaakte inhoud (plain text + optioneel HTML +
optionele bijlagen, v0.1.10) — zó zonder eigen SMTP-config. De relay blijft
**template-vrij**: de callende service rendert zelf (auth-service doet dat
sinds v0.1.10 uit `templates/mail/*` + `mail-templates.properties`) en
stuurt de afgemaakte inhoud door. Nu de callende service: auth-service
(wachtwoord-reset + uitnodigingen + e-mailwijziging, best-effort).

Alleen **intern** bereikbaar (kitchensync-internal netwerk; de gateway
routeert `/mail` niet) — er zijn geen app-gebruikers die rechtstreeks
mailen. Synchrones verzenden: de call retourneert pas nadat de relay het
bericht naar de SMTP-server heeft afgegeven.

## Endpoint (zie `docs/API.md` §9)

- `POST /mail/send` — `{to, subject, text, html?, attachments?}` → `200`
  verzonden · `400 VALIDATION_ERROR` (veldfout, o.a. ongeldige base64 bijlage)
  · `502 SMTP_ERROR` (versturen mislukt)
- `attachments` (v0.1.10): `[{fileName, contentType?, contentId?, base64}]` —
  met `contentId` een **inline**-bijlage (`cid:{contentId}` in html; bv. het
  mail-logo), anders gewone bijlage; met bijlagen → `multipart/mixed`

## Bouwen & draaien

```bash
bash scripts/run-mvn.sh mail-service verify   # unit + integration (JavaMailSender gemockt)
docker compose up --build  # standalone: relay + Mailpit-inbox op :8025
```

| Onderdeel | Port |
|---|---|
| mail-service | 8087 |
| mailpit (SMTP / inbox) | 1025 / 8025 (alleen standalone) |

## Variabelen

| Env | Default | Omschrijving |
|---|---|---|
| `MAIL_HOST` | `localhost` | SMTP-server (dev: `mailpit`) |
| `MAIL_PORT` | `1025` | SMTP-poort |

## Secrets

Alleen de SMTP-credentials — in dev (Mailpit) niet nodig. Productie:
`MAIL_HOST`/`MAIL_PORT` (+ optioneel `MAIL_USERNAME`/`MAIL_PASSWORD`)
via `.env`, nooit in de repo.


## Gebruik

De relay heeft géén gateway-route: alleen services op het interne
netwerk roepen hem aan. auth-service stuurt er via dit endpoint
naar toe (bijv. voor uitnodigingen en wachtwoord-reset):

```bash
curl -X POST http://mail-service:8087/mail/send \
  -H "Content-Type: application/json" \
  -d '{"to": "lid@example.com", "subject": "Uitnodiging voor KitchenSync", "text": "Je bent uitgenodigd!"}'
```

Er is geen template-logica in de relay: de caller stuurt de volledige
inhoud (text en optioneel html) mee.

## Bijdragen

Werk in een branch en open een pull request — `main`/`master` is een
protected branch; directe pushes zijn niet toegestaan en de CI
(lint + tests) moet groen zijn vóór merge. Volledige richtlijnen:
[`CONTRIBUTING.md`](CONTRIBUTING.md). Voor een wijziging geldt:
endpoint in `docs/API.md` + implementatie + tenancy-check + test.

## Agent Readiness

[![Agent Readiness — Level 5 · 95%](https://img.shields.io/badge/Agent%20Readiness-Level%205--95%25-brightgreen)](https://github.com/kodustech/agent-readiness)

Gemeten op **2026-12-20** met `@kodus/agent-readiness` (via `npx`), vanuit
deze service-map:

```bash
npx @kodus/agent-readiness . --no-web --format json
```

Met `--ai` (lokale LLM-router, model `muse-glimmer-1.5-30b`):
de 4 AI-criteria worden beoordeeld door het model; `bundle-analysis`
blijft onmogelijk voor Java. Resultaat: **level 5, 35/37 checks (95%)** —
maximaal level. Het enige falende criterium is `bundle-analysis`
(alleen webpack/size-limit; voor Java zinloos).

| Pillar | Score |
|---|---|
| Style & Linting | 5/6 (83%) |
| Testing | 6/6 (100%) |
| Documentation | 8/8 (100%) |
| Dev Environment | 4/4 (100%) |
| CI/CD | 6/6 (100%) |
| Code Health | 1/2 (50%) |
| Security | 5/5 (100%) |

Let op: de meting gebeurt in **isolatie per service-map**. De repo-brede
CI (`.github/workflows/ci.yml`), `AGENTS.md` (AI-context) en de
test-infrastructuur leven op repo-root en worden hier dus niet gezien —
de score is een ondergrens voor de service als zelfstandige repo, geen
oordeling over de KitchenSync-stack als geheel. De tool herkent het
test-framework hier overigens niet (de tests draaien via Maven/JUnit, maar
dat patroon wordt niet als test-framework-config geteld).
