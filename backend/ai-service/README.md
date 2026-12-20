# ai-service

[![Agent Readiness — Level 5 · 95%](https://img.shields.io/badge/Agent%20Readiness-Level%205--95%25-brightgreen)](https://github.com/kodustech/agent-readiness)

LLM-proxy met een **LLM-instelling per huishouden** (API.md §8): de OWNER stelt
**base-URL, API-key en model** in; alle leden van dat huishouden krijgen daarna
de AI — model-lijsting, een AI-weekmenu en recept-generatie. De service bewaart
zelf géén recepten of weekplannen: die blijven eigendom van respectievelijk
recipe-service en planning-service.

De API-key wordt **versleuteld opgeslagen** (AES-256-GCM, willekeurige IV
per write, master-key `AI_ENCRYPTION_KEY`) en **nooit** naar een client
teruggestuurd — de API retourneert hoogstens `keyPreview` (laatste 4
tekens). De ruwe key leeft alleen in het geheugen voor de call naar de
provider (`Authorization: Bearer <key>`).

## Endpoints (zie `docs/API.md` §8)

| Methode | Path | Rol | Omschrijving |
|---|---|---|---|
| GET | `/ai/settings` | lid | `{configured, baseUrl?, model?, keyPreview?}` |
| PUT | `/ai/settings` | OWNER | `{baseUrl, apiKey?, model?}` → nieuwe view; key leeg = bestaande blijft |
| DELETE | `/ai/settings` | OWNER | instelling + key wissen (204) |
| GET | `/ai/models` | lid | proxy → `{base}/models` met de opgeslagen key als Bearer-token |
| POST | `/ai/suggest-menu` | lid | AI-weekmenu: roept de deterministische motor van planning-service aan (`POST /internal/week-menu`) en laat de LLM alleen kiezen uit de veilige, gescorede kandidatenlijsten per dag; retour = `WeekMenuProposal` (§5) + `reason` per dag |
| POST | `/ai/suggest-menu/cancel` | lid | in-vlucht-provider-call annuleren via header `X-Request-Id` |
| POST | `/ai/generate-recipe` | lid | recept-**voorstel** (`RecipeProposal`) op basis van server-side verzamelde context (producten, receptnamen, allergen-/productcategorie-masterlists, allergenen + te-voorkomende producten van alle leden en kindprofielen); niets bewaard — de app slaat pas op na goedkeuring. Optionele header `X-Request-Id` |
| POST | `/ai/generate-recipe/cancel` | lid | in-vlucht-provider-call annuleren via header `X-Request-Id` (204) |
| DELETE | `/internal/households/{id}` | intern | cascade van `DELETE /auth/households/{id}` (API.md §3) — géén publiek route |

Rollen (de gateway zet `X-Household-Role` uit de JWT): **OWNER** beheert
(`PUT`/`DELETE`; als MEMBER → `403 FORBIDDEN`), elk **lid** leest en gebruikt.

## Bouwen & draaien

```bash
bash scripts/run-mvn.sh ai-service verify   # unit- + integratie-tests (Testcontainers Postgres)
docker compose up --build                   # standalone (service + eigen Postgres `aidb`)
```

| Onderdeel | Port |
|---|---|
| ai-service | 8086 |
| postgres (`aidb`) | 5432 (container; geen host-poort in de compose) |

## Variabelen

| Env | Default | Omschrijving |
|---|---|---|
| `SERVER_PORT` | `8086` | service-port |
| `DB_URL` | `jdbc:postgresql://localhost:15436/aidb` | Postgres (eigen DB `aidb`; in de compose `postgres:5432`) |
| `DB_USER` / `DB_PASSWORD` | `kitchensync` / `kitchensync` | |
| `AI_ENCRYPTION_KEY` | dev-default in `application.yml` | **master-key voor de API-keys: 64 hex-tekens (32 bytes)**. Productie: alleen via `.env`. |
| `LLM_REQUEST_TIMEOUT` | `PT2M` | timeout naar de provider |
| `LLM_MAX_OUTPUT_TOKENS` | `4096` | max token-antwoord |
| `RECIPE_BASE_URL` | `http://localhost:8082` | recipe-service (context voor `generate-recipe`) |
| `AUTH_BASE_URL` | `http://localhost:8081` | auth-service (allergenen/te-voorkomende producten) |
| `PLANNING_BASE_URL` | `http://localhost:8083` | planning-service (deterministische weekmenu-motor) |

## Secrets

- **`AI_ENCRYPTION_KEY`** (master-key): een echte key hoort in `infra/.env`
  (ge-ignored) — nooit in de repo. Met de dev-default uit `application.yml`
  zijn opgeslagen keys alleen beschermd tegen wie géén toegang heeft tot
  de database/server zelf. De key
  **niet** wijzigen terwijl er huishoudens met een key bestaan: dan zijn die
  niet meer te ontsleutelen ("Vul de API-key opnieuw in").
- De **per-huishouden API-keys** staan AES-256-GCM-versleuteld in de DB
  (`ai_settings.api_key_enc`), nooit in cleartext, nooit in logs, nooit in
  responses.

## Gebruik

Alle calls gaan via de gateway (`http://localhost:8080`) met een
access-token; de gateway zet de tenant-headers zelf. OWNER stelt eerst de
LLM-instelling in:

```bash
curl -X PUT http://localhost:8080/ai/settings \
  -H "Authorization: Bearer <access-token>" \
  -H "Content-Type: application/json" \
  -d '{"baseUrl": "http://localhost:12357/v1", "apiKey": "<provider-key>", "model": "muse-glimmer-1.5-30b"}'

curl http://localhost:8080/ai/models \
  -H "Authorization: Bearer <access-token>"

curl -X POST http://localhost:8080/ai/suggest-menu \
  -H "Authorization: Bearer <access-token>" \
  -H "Content-Type: application/json" \
  -d '{"from": "2026-12-21"}'

curl -X POST http://localhost:8080/ai/generate-recipe \
  -H "Authorization: Bearer <access-token>" \
  -H "Content-Type: application/json" \
  -d '{"description": "snelle pasta met courgette", "portions": 4}'
```

`POST /ai/suggest-menu` retourneert een `WeekMenuProposal` (zelfde vorm
als `POST /planning/week-menu`) dat de app in 1 tap kan `apply`-en via
`POST /planning/week-menu/apply`. Annuleren van een lopende generatie:
`POST /ai/generate-recipe/cancel` met de `X-Request-Id`-header van de
oorspronkelijke call.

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
oordeling over de KitchenSync-stack als geheel. Sterkst zijn Dev
Environment (4/4) en Testing; de service heeft nu een eigen
`.github/workflows/ci.yml` (standalone), maar de repo-brede CI blijft
de autoritatieve.
