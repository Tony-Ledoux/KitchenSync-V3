# file-service

Mediaopslag. Handelt **upload/download/delete** van JPG/PNG (max 8 MB) af op
**RustFS** (S3-compatibel). Paden zijn tenant-gescopet: `public/...` (vrij) vs
`{householdId}/...` (tenant-check op het pad; buiten-jouw-tenant = 404).

De eigenaars-referenties wonen bij de domein-services — deze service slaat alleen
bytes op.

## Endpoints (zie `docs/API.md` §7)

- `POST /files` — multipart upload (`file` + `scope` + `recipeId?`) → `{ref}`
- `GET /files/{path...}` — bestand stroomen (tenant-check)
- `DELETE /files/{path...}` — verwijderen

## Bouwen & draaien

```bash
mvn verify                 # unit-tests (geen echte S3 nodig)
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
| `S3_ACCESS_KEY` / `S3_SECRET_KEY` | `kitchensync` | S3-credentials |
| `S3_BUCKET` | `kitchensync-media` | Bucketnaam |
| `MAX_FILE_SIZE` | `8MB` | Uploadlimiet |

## Secrets

De S3-credentials komen uit de `.env` (`S3_ACCESS_KEY` / `S3_SECRET_KEY`). Geen
andere secrets. Het S3-secret is een **dev-default**; zet in productie een echte
waarde.
