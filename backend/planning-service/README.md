# planning-service

[![Agent Readiness — Level 5 · 95%](https://img.shields.io/badge/Agent%20Readiness-Level%205--95%25-brightgreen)](https://github.com/kodustech/agent-readiness)

Maaltijdplanning. Beheert het weekplan (hoofdgerecht + dessert per dag),
aanwezigheid per dag, een deterministische **weekmenu-generator** en de
gezamenlijke **boodschappenlijst met SSE-live-sync**; plus
missing-items (tekorten uit de geplande week tegen de voorraad). De
generator is veiligheid-vóór-keur: eerst een strikte filter op allergenen
en te-voorkomende producten van de aanwezigen, dan scoring op
recept-ratings (verjaardag weegt ×2). Kookstatussen, meal-ratings,
roosters en restjes (`POST /planning/leftovers`) blijven gecontracteerd
maar niet geïmplementeerd.

Woont op **Postgres**. Roert voor recepten/ratings bij recipe-service, voor
leden/kindprofielen bij auth-service en voor de voorraad bij
stock-service.

## Endpoints (zie `docs/API.md` §5)

- `GET /planning/week?from=YYYY-MM-DD` — weekoverzicht (7 dagen)
- `GET/POST /planning/meals` · `PATCH/DELETE /planning/meals/{id}`
- `GET /planning/suggestions?date=YYYY-MM-DD&type=MAIN|DESSERT` — veilige picker
- `GET /planning/presence?from=&to=` · `PATCH /planning/presence/{date}`
- `POST /planning/week-menu` — deterministisch voorstel (niet opgeslagen)
- `POST /planning/week-menu/apply` — atome vervanging van het 7-daags venster
- `GET /planning/missing-items?from=YYYY-MM-DD` — tekorten tegen de voorraad
- `GET/POST /planning/shoppinglist` · `PATCH/DELETE /planning/shoppinglist/{id}`
- `POST /planning/shoppinglist/from-missing` — tekorten toevoegen aan de lijst
- `DELETE /planning/shoppinglist` — alles wissen
- `GET /planning/shoppinglist/events` — **SSE-stream** (`item-added`,
  `item-changed`, `item-removed`, `list-cleared`, `pong`)
- Intern (niet via gateway): `POST /internal/week-menu` (per-dag
  kandidatenlijsten voor ai-service) · `DELETE /internal/households/{id}`

## Bouwen & draaien

```bash
bash scripts/run-mvn.sh planning-service verify   # unit + Testcontainers (Postgres)
docker compose up --build  # standalone met eigen Postgres
```

| Onderdeel | Port |
|---|---|
| planning-service | 8083 |
| postgres (`planningdb`) | 5432 (container; geen host-poort in de compose) |

## Variabelen

| Env | Default | Omschrijving |
|---|---|---|
| `DB_URL` / `DB_USER` / `DB_PASSWORD` | `...15433/planningdb` / `kitchensync` | Postgres (in de compose `postgres:5432`) |
| `AUTH_BASE_URL` | `http://localhost:8081` | auth-service (leden/kindprofielen) |
| `STOCK_BASE_URL` | `http://localhost:8084` | stock-service (missing-items) |
| `RECIPE_BASE_URL` | `http://localhost:8082` | recipe-service (recepten/producten/ratings) |
| `BIRTHDAY_WEIGHT` | `2` | Gewicht jarige in de weekmenu-scoring |
| `VARIETY_PENALTY` | `3` | Straf voor reeds in de week geplande recepten |
| `SSE_TIMEOUT` | `0` | 0 = stream mag oneindig open blijven |

## Secrets

Alleen de Postgres-credentials (via `DB_PASSWORD` in de `.env`). Geen andere secrets.


## Gebruik

Weekplan en boodschappenlijst via de gateway met een access-token:

```bash
curl http://localhost:8080/planning/week \
  -H "Authorization: Bearer <access-token>"

curl -X POST http://localhost:8080/planning/meals \
  -H "Authorization: Bearer <access-token>" \
  -H "Content-Type: application/json" \
  -d '{"date": "2026-12-21", "recipeId": "<recipe-id>", "type": "DINER"}'
```

De boodschappenlijst wordt live gesynchroniseerd via
`GET /planning/shoppinglist/events` (SSE).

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
oordeling over de KitchenSync-stack als geheel.
