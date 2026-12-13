# stock-service

Inventaris. Beheert de **opslaglocaties** (IJZKAST / DIEPVRIEZER / KAST / ANDER + naam)
en de **huishouden-voorraad** — catalogus- of custom-items, met vervaldata, restjes en
consume-boeking. De **globale productcatalogus** woont bij **recipe-service**
(API.md §4, v0.1.15 — `GET /recipes/products`); deze service heeft er géén client naar.

Woont op **Postgres**.

## Endpoints (zie `docs/API.md` §6)

- `GET/POST /stock/locations` · `PATCH/DELETE /stock/locations/{id}`
- `GET/POST /stock/inventory` · `PATCH/DELETE /stock/inventory/{id}`
- `POST /stock/inventory/{id}/consume` — boeking tijdens kookflow
- `GET /stock/inventory/expiring?days=7` — spoedig verlopend

## Bouwen & draaien

```bash
mvn verify                 # unit + Testcontainers (Postgres)
docker compose up --build  # standalone met eigen Postgres
```

| Onderdeel | Port |
|---|---|
| stock-service | 8084 |
| postgres (stockdb) | 5432 (container) |

## Variabelen

| Env | Default | Omschrijving |
|---|---|---|
| `DB_URL` / `DB_USER` / `DB_PASSWORD` | `...15434/stockdb` / `kitchensync` | Postgres |
| `EXPIRY_WARNING_DAYS` | `7` | "Spoedig verlopend"-horizon |

## Secrets

Alleen de Postgres-credentials (via `DB_PASSWORD` in de `.env`). Geen andere secrets.
