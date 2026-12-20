# Architectuur — ai-service

LLM-proxy met een instelling **per huishouden** (base-URL, API-key
AES-256-GCM-versleuteld in de DB, model). De service praat nooit direct
met de frontend; alleen de gateway routeert `/ai/**`.

## Componenten

- `web/` — controllers voor `POST /ai/suggest-menu`, `POST /ai/generate-recipe`
  (beide met `/cancel`-variant) en interne cascade-cleanup.
- `service/` — prompt-bouw, LLM-calls en parsing van de JSON-responses.
- `security/` — versleuteling van de huishoud-API-keys (`AiKeyCipher`).
- Store: Postgres `aidb` (instellingen per huishouden).

## Flows

1. Client vraagt een weekmenu of recept aan via de gateway.
2. De service leest de LLM-instelling van het huishouden en de context
   (producten uit recipe-service, week uit planning-service).
3. De LLM-call is JSON-only en wordt geparseerd naar een domeinmodel.
4. Annuleren via `/cancel` stopt een lopende generatie.

## Tenancy

Elke query filtert op `householdId` (gateway-headers). API-keys verlaten
de service nooit in responses of logs.
