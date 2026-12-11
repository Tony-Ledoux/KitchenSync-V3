# planning-service

Maaltijdplanning. Beheert het weekplan, aanwezigheidsroosters, **meal-ratings**
(aanwezigheidsgewogen), de **boodschappenlijst met SSE** en de
**suggestie-voorrang** (rating + allergenen van de aanwezigen). Roert voor
missing-items en restjes bij stock/recipe aan.

Woont op **Postgres**.

## Endpoints (zie `docs/API.md` §5)

- `GET /planning/week?from=YYYY-MM-DD`
- `GET/POST /planning/meals` · `PATCH/DELETE /planning/meals/{id}`
- `GET /planning/suggestions?date=YYYY-MM-DD`
- `POST /planning/meals/{id}/start-cooking` · `.../complete` · `.../rating`
- `GET /planning/meals/{id}/ratings` · `.../missing-items` · `.../to-shopping`
- `GET/POST/DELETE /planning/shoppinglist` · `.../items` · `.../items/{id}`
- `GET /planning/shoppinglist/events` — **SSE-stream**
- `GET/PUT /planning/schedules` · `.../schedules/{profileId}`
- `POST /planning/leftovers`

## Bouwen & draaien

```bash
mvn verify                 # unit + Testcontainers (Postgres)
docker compose up --build  # standalone met eigen Postgres
```

| Onderdeel | Port |
|---|---|
| planning-service | 8083 |
| postgres (planningdb) | 5432 (container) |

## Variabelen

| Env | Default | Omschrijving |
|---|---|---|
| `DB_URL` / `DB_USER` / `DB_PASSWORD` | `...15433/planningdb` / `kitchensync` | Postgres |
| `STOCK_BASE_URL` | `http://localhost:8084` | stock-service (missing-items, leftovers) |
| `RECIPE_BASE_URL` | `http://localhost:8082` | recipe-service |
| `SSE_TIMEOUT` | `0` | 0 = stream mag oneindig open blijven |

## Secrets

Alleen de Postgres-credentials (via `DB_PASSWORD` in de `.env`). Geen andere secrets.
