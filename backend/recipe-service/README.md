# recipe-service

Voedseldomein. Beheert de **allergen-masterlist**, de **globale receptencatalogus**
(ge-seed, alleen-lezen) en de **huishouden-recepten** (privé, CRUD, fork met
herkomstlink). Foto's worden als `ref` opgeslagen naar de file-service.

Woont op **MongoDB** (document-vormig recept-model).

## Endpoints (zie `docs/API.md` §4)

- `GET /recipes/allergens` — masterlist voor de UI-dropdown
- `GET /recipes/catalog` — globale catalogus (`?search=&page=&size=`)
- `GET/POST /recipes` · `GET/PATCH/DELETE /recipes/{id}`
- `POST /recipes/{id}/fork` — globaal recept kopiëren naar het huishouden
- `PUT /recipes/{id}/photos` — galerij bijwerken

## Bouwen & draaien

```bash
mvn verify                 # unit + Testcontainers (Mongo)
docker compose up --build  # standalone met MongoDB
```

| Onderdeel | Port |
|---|---|
| recipe-service | 8082 |
| mongodb | 27017 (container) |

## Variabelen

| Env | Default | Omschrijving |
|---|---|---|
| `MONGO_URI` | `mongodb://kitchensync:kitchensync@localhost:127017/recipes` | Mongo-connectie |

## Secrets

Alleen de Mongo-credentials (via `MONGO_PASSWORD` in de `.env`). Geen andere secrets.
