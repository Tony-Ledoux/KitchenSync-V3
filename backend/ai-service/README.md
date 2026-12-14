# ai-service

LLM-proxy **met een LLM-instelling per huishouden** (API.md §8, v0.1.21):
de eigenaar van een huishouden stelt **base-URL, API-key en model** in;
alle leden van dat huishouden krijgen daarna de AI (model-lijsting, en
later: weekmenu-voorstel + recept-generatie — zie `docs/API.md` §8).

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
| DELETE | `/internal/households/{id}` | intern | cascade van `DELETE /auth/households/{id}` (API.md §3) — géén publiek route |

Rollen (de gateway zet `X-Household-Role` uit de JWT): **OWNER** beheert
(`PUT`/`DELETE`; als MEMBER → `403 FORBIDDEN`), elk **lid** leest en
gebruikt. `POST /ai/suggest-menu` en `POST /ai/generate-recipe` staan in
het contract (§8) maar zijn nog niet geïmplementeerd.

## Bouwen & draaien

```bash
bash scripts/run-mvn.sh ai-service verify   # unit- + integratie-tests (Testcontainers Postgres)
docker compose up --build                   # standalone (service + eigen Postgres 15436)
```

| Onderdeel | Port |
|---|---|
| ai-service | 8086 |
| postgres-ai (`aidb`) | 15436 |

## Variabelen

| Env | Default | Omschrijving |
|---|---|---|
| `SERVER_PORT` | `8086` | service-port |
| `DB_URL` | `jdbc:postgresql://localhost:15436/aidb` | Postgres (eigen DB `aidb`) |
| `DB_USER` / `DB_PASSWORD` | `kitchensync` / `kitchensync` | |
| `AI_ENCRYPTION_KEY` | dev-default in `application.yml` | **master-key voor de API-keys: 64 hex-tekens (32 bytes)**. Productie: alleen via `.env`. |
| `LLM_REQUEST_TIMEOUT` | `PT2M` | timeout naar de provider |
| `LLM_MAX_OUTPUT_TOKENS` | `4096` | max token-antwoord (nuttig zodra suggest-menu/generate-recipe er komen) |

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
