# stock-service

[![Agent Readiness — Level 4 · 92%](https://img.shields.io/badge/Agent%20Readiness-Level%204--92%25-green)](https://github.com/kodustech/agent-readiness)

Inventaris. Beheert de **opslaglocaties** (IJSKAST / DIEPVRIEZER / KAST /
ANDER, met naam + fysieke ruimte; `(name, physicalLocation)` uniek per
huishouden) en de **huishouden-voorraad** — catalogus- of custom-items met
numerieke hoeveelheid + statische eenheid (de server trekt af bij
`consume`/`split`), vervaldata, de Inname (staging, `locationId = null`),
restjes en voedselveiligheid: **thaw-status** (uit de vriezer halen zet
`thawed = true`), de **refreeze-regel** (`409 REFREEZE_CONFIRMATION_REQUIRED`
zonder `confirmRefreeze: true`) en **geopend**-tracking. Verwijderen
registreert een discard-log → de weggegooid/verlopen-stats van het
Home-dashboard (`DELETE` = afval; `consume` telt níét mee).

De **globale productcatalogus** woont bij **recipe-service** (API.md §4) —
deze service heeft er géén client naar; items verwijzen er alleen naar via
`productId`.

Woont op **Postgres**.

## Endpoints (zie `docs/API.md` §6)

- `GET/POST /stock/locations` · `PATCH/DELETE /stock/locations/{id}`
- `GET/POST /stock/inventory` · `PATCH/DELETE /stock/inventory/{id}`
- `GET /stock/inventory?locationId=&staged=&expiringWithin=&search=`
- `POST /stock/inventory/{id}/consume` — deels of volledig verbruiken
- `POST /stock/inventory/{id}/split` — deel afsplitsen als nieuw item
- `GET /stock/inventory/expiring?days=7` — spoedig verlopend
- `GET /stock/inventory/discard-stats` — weggegooid & verlopen (week/maand/jaar)
- Intern: `DELETE /internal/households/{id}` (cascade van
  `DELETE /auth/households/{id}`)

## Bouwen & draaien

```bash
bash scripts/run-mvn.sh stock-service verify   # unit + Testcontainers (Postgres)
docker compose up --build  # standalone met eigen Postgres
```

| Onderdeel | Port |
|---|---|
| stock-service | 8084 |
| postgres (`stockdb`) | 5432 (container; geen host-poort in de compose) |

## Variabelen

| Env | Default | Omschrijving |
|---|---|---|
| `DB_URL` / `DB_USER` / `DB_PASSWORD` | `...15434/stockdb` / `kitchensync` | Postgres (in de compose `postgres:5432`) |
| `EXPIRY_WARNING_DAYS` | `7` | "Spoedig verlopend"-horizon |
| `LEFTOVERS_DEFAULT_DAYS_IJSKAST` / `..._DIEPVRIEZER` / `..._KAST` / `..._ANDER` | `3` / `90` / `2` / `2` | Standaard-verval voor restjes (`PREPARED_MEAL`) zonder expliciete datum |

## Secrets

Alleen de Postgres-credentials (via `DB_PASSWORD` in de `.env`). Geen andere secrets.


## Gebruik

Voorraad inname en ophalen via de gateway met een access-token:

```bash
curl http://localhost:8080/stock/inventory \
  -H "Authorization: Bearer <access-token>"

curl -X POST http://localhost:8080/stock/inventory \
  -H "Authorization: Bearer <access-token>" \
  -H "Content-Type: application/json" \
  -d '{"customName": "melk", "quantity": 1.0, "unit": "liter", "expiresAt": "2026-12-27"}'
```

`quantity` + `unit` zijn verplicht; `locationId` en `expiresAt` zijn
optioneel. Tenancy loopt uitsluitend via de gateway-headers.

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
