# ai-service

LLM-proxy (bring-your-own-key). Biedt **model-lijsting**, een **weekmenu-voorstel**
en **recept-generatie**. Bouwt de prompt, verzamelt cross-service context
(planning/recipe/stock) en valideert de LLM-JSON naar het domeinmodel.

De LLM-base-url, key en model reizen **per request** mee
(`X-Llm-Base-Url` / `X-Llm-Api-Key` / `X-Llm-Model`). Deze service slaat ze
**nooit** op en logt ze **nooit**.

## Endpoints (zie `docs/API.md` §8)

- `GET /ai/models` — proxy → provider `/models` (dropdown in de app)
- `POST /ai/suggest-menu` — `{weekFrom, presentProfiles?}` → gevalideerd menu-voorstel
- `POST /ai/generate-recipe` — `{description?, avoidAllergens, useFromStock, portions?}` → gevalideerd recept

## Bouwen & draaien

```bash
mvn verify                 # unit-tests (mock-LLM, geen live provider)
docker compose up --build  # standalone (alleen de service)
```

| Onderdeel | Port |
|---|---|
| ai-service | 8086 |

## Variabelen

| Env | Default | Omschrijving |
|---|---|---|
| `LLM_REQUEST_TIMEOUT` | `PT2M` | Timeout naar de provider |
| `LLM_MAX_OUTPUT_TOKENS` | `4096` | Max token-antwoord |
| `RECIPE_BASE_URL` | `http://localhost:8082` | recipe-service (context) |
| `PLANNING_BASE_URL` | `http://localhost:8083` | planning-service (context) |
| `STOCK_BASE_URL` | `http://localhost:8084` | stock-service (context) |

## Secrets

De LLM-key is **BYO-key** en reist per request mee — ze staat nergens opgeslagen.
Deze service heeft géén eigen secrets.
