# recipe-service

[![Agent Readiness — Level 5 · 95%](https://img.shields.io/badge/Agent%20Readiness-Level%205--95%25-brightgreen)](https://github.com/kodustech/agent-readiness)

Voedseldomein. Beheert de **allergen-masterlist** (EU-14, leesbare slugs),
de **productcatalogus** (ge-seed: 40 globale producten in 8 categorieën,
alleen-lezen, + eigen producten per huishouden), de **globale
receptencatalogus** (ge-seed: 10 recepten in 8 recept-categorieën,
alleen-lezen) en de **huishouden-recepten** (privé, CRUD, met
huishoudens-ratings per profiel — ook "namens kind"). Forken van globale
recepten bestaat niet meer (opgeheven in v0.1.31). Foto's worden als `ref`
opgeslagen naar de file-service.

Woont op **MongoDB** (document-vormig recept/product-model).

## Endpoints (zie `docs/API.md` §4)

- `GET /recipes/allergens` — allergen-masterlist (EU-14, ge-seed bij opstart)
  met `[{id, name, examples[]}]` — `id` = leesbare slug (bv. `gluten`)
- `GET /recipes/catalog` — globale receptcatalogus (`?search=&category=&page=&size=`)
- `GET/POST /recipes` · `GET/PATCH/DELETE /recipes/{id}` — huishoudrecepten
  (`?search=&category=&page=&size=&sort=`)
- `PUT /recipes/{id}/photos` — galerij bijwerken
- `POST/GET /recipes/{id}/ratings` · `GET /recipes/{id}/ratings/average`
  · `DELETE /recipes/{id}/ratings?profileId=` — beoordelingen (1–5, upsert
  per huishouden + recept + profiel; `forProfileId` = kindprofiel)
- `GET /recipes/products?search=&category=&scope=&page=&size=` — productcatalogus
  (globale + eigen huishouden; `scope=global|household`)
- `POST /recipes/products` — nieuw huishoud-eigen product
  (onbekende `category` → `400`; globale producten worden hier níét aangemaakt)
- `GET /recipes/products/{id}` · `PATCH`/`DELETE /recipes/products/{id}`
  (PATCH/DELETE alleen eigen; globaal of andermans → `404`; DELETE = soft)
- `GET /recipes/product-categories` — categorie-masterlist (8, ge-seed)

## Bouwen & draaien

```bash
bash scripts/run-mvn.sh recipe-service verify   # unit + Testcontainers (Mongo)
docker compose up --build  # standalone met MongoDB
```

| Onderdeel | Port |
|---|---|
| recipe-service | 8082 |
| mongodb | 27017 (container; in de compose `mongodb:27017`) |

## Variabelen

| Env | Default | Omschrijving |
|---|---|---|
| `MONGO_URI` | `mongodb://kitchensync:kitchensync@localhost:127017/recipes?authSource=admin` | Mongo-connectie (lokaal; in de compose `mongodb:27017`) |
| `AUTH_BASE_URL` | `http://localhost:8081` | auth-service (kindprofiel-validatie bij ratings "namens kind") |

> **Boot 4-aandachtspunt:** de Mongo-property heet nu `spring.mongodb.uri`
> (niet `spring.data.mongodb.uri` — deprecated en wordt genegeerd in
> Spring Boot 4). Zie `application.yml`.

## Secrets

Alleen de Mongo-credentials (via `MONGO_PASSWORD` in de `.env`). Geen andere secrets.


## Gebruik

Recepten en de productcatalogus via de gateway met een access-token:

```bash
curl http://localhost:8080/recipes \
  -H "Authorization: Bearer <access-token>"

curl -X POST http://localhost:8080/recipes \
  -H "Authorization: Bearer <access-token>" \
  -H "Content-Type: application/json" \
  -d '{"name": "Pasta met courgette", "description": "Snelle weekdagpasta", "category": "hoofdgerechten"}'

curl http://localhost:8080/recipes/<id>/ratings/average \
  -H "Authorization: Bearer <access-token>"
```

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
