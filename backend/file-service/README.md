# file-service

[![Agent Readiness — Level 4 · 92%](https://img.shields.io/badge/Agent%20Readiness-Level%204--92%25-green)](https://github.com/kodustech/agent-readiness)

Mediaopslag. Handelt **upload/download/delete** van JPG/PNG (max 8 MB) af op
**RustFS** (S3-compatibel). Paden zijn tenant-gescopet: `public/...` (vrij) vs
`{householdId}/...` (tenant-check op het pad; buiten-jouw-tenant = 404).

De eigenaars-referenties wonen bij de domein-services — deze service slaat
alleen bytes op, er is géén eigen metadata-DB. Bij opstart seedt de service
de catalogus-tegels (`public/catalog/`) en receptafbeeldingen
(`public/recipes/`) uit de classpath, met een deterministische
tegel-fallback als een echte PNG ontbreekt of onleesbaar is.

## Endpoints (zie `docs/API.md` §7)

- `POST /files` — multipart upload (`file` + `scope`
  `recipes|products|avatars|catalog` + `recipeId?` voor de galerij) → `{ref}`
- `GET /files/{path...}` — bestand stroomen (tenant-check; `public` vrij leesbaar)
- `DELETE /files/{path...}` — verwijderen (eigen tenant of `public`)

Fouten: niet-JPG/PNG → `415`; groter dan 8 MB → `413`; onbekende `scope`
of `recipeId` bij een andere scope → `400`.

## Bouwen & draaien

```bash
bash scripts/run-mvn.sh file-service verify   # unit-tests (geen echte S3 nodig)
docker compose up --build  # standalone met RustFS
```

| Onderdeel | Port |
|---|---|
| file-service | 8085 |
| rustfs (S3 / console) | 9000 / 9001 |

## Variabelen

| Env | Default | Omschrijving |
|---|---|---|
| `S3_ENDPOINT` | `http://localhost:9000` | RustFS-endpoint |
| `S3_REGION` | `us-east-1` | |
| `S3_ACCESS_KEY` / `S3_SECRET_KEY` | `kitchensync` | S3-credentials |
| `S3_BUCKET` | `kitchensync-media` | Bucketnaam |
| `CATALOG_PHOTOS_SEED` | `true` | Catalogus-tegels seedden bij opstart |
| `RECIPE_PHOTOS_SEED` | `true` | Receptafbeeldingen seedden bij opstart |

## Secrets

De S3-credentials komen uit de `.env` (`S3_ACCESS_KEY` / `S3_SECRET_KEY`).
Geen andere secrets. Het S3-secret is een **dev-default**; zet in productie
een echte waarde.


## Gebruik

Upload en download gaan via de gateway met een access-token; de
sleutel bevat het huishouden en wordt server-side getoetst:

```bash
curl -X POST http://localhost:8080/files \
  -H "Authorization: Bearer <access-token>" \
  -F "file=@foto.jpg"

curl http://localhost:8080/files/<huishouden>/foto.jpg \
  -H "Authorization: Bearer <access-token>" -o foto.jpg
```

Uploads zijn beperkt tot JPG/PNG en maximaal 8 MB.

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
| Testing | 5/6 (83%) |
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
