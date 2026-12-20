# KitchenSync backend

De backend van KitchenSync als zelfstandig opleverbaar item: **8 onafhankelijke
Spring Boot 4-services** (JDK 21, Maven 3.9) achter één API-gateway, met een
eigen `pom.xml`, `Dockerfile`, `docker-compose.yml` en `README.md` per service.
De Flutter-frontend praat alleen via de gateway; er zijn géén publieke
service-URL's. Het API-contract staat in `../docs/API.md` (bron van
waarheid) — pas dat en de code tegelijk aan.

## Services

| Service | Port | Store | Wat |
|---|---|---|---|
| `api-gateway` | 8080 | — | Enige ingang: RS256-verificatie (publieke key), token strippen, tenant-headers (`X-User-Id` / `X-Household-Id` / `X-Household-Role`), transparent refresh + reuse-detectie, rate limiting, CORS |
| `auth-service` | 8081 | Postgres `authdb` | Identiteit & tenancy: accounts, huishoudens (tenants), lidmaatschap, kindprofielen, uitnodigingen, wachtwoord-reset/e-mailwijziging, JWT-issue (access + roterende refresh) |
| `recipe-service` | 8082 | MongoDB | Voedseldomein: allergen-masterlist (EU-14), productcatalogus (40 globale producten / 8 categorieën), globale receptencatalogus (10, alleen-lezen), huishoud-recepten + ratings |
| `planning-service` | 8083 | Postgres `planningdb` | Weekplan (hoofd + dessert), aanwezigheid per dag, deterministische weekmenu-generator, boodschappenlijst met SSE-live-sync, missing-items |
| `stock-service` | 8084 | Postgres `stockdb` | Opslaglocaties + voorraad: Inname, hoeveelheden/eenheden, verval, thaw/refreeze, consume/split, discard-stats |
| `file-service` | 8085 | RustFS (S3) | Media-upload/download/delete (JPG/PNG, max 8 MB), tenant-check op het pad |
| `ai-service` | 8086 | Postgres `aidb` | LLM-proxy met instelling per huishouden (base-URL, API-key AES-256-GCM-versleuteld, model): model-lijsting, AI-weekmenu, recept-generatie |
| `mail-service` | 8087 (intern) | — | Dunne SMTP-relay: de enige SMTP-verbinding; geen gateway-route, alleen intern bereikbaar |

Elke service draagt een eigen `LICENSE` (MIT, © 2026 Tony Ledoux).

## Hardnekkige regels (zie ook `../AGENTS.md`)

- **Tenancy:** elke query/schrijfopdracht filtert op `householdId`.
  Tenant-context komt alleen uit de gateway-headers — nooit uit de
  request-body. Buiten-jouw-tenant = `404`.
- **Token-strippen:** services zien nooit `Authorization`; de gateway verwijdert hem.
- **Refresh-rotatie + reuse-detectie:** nieuwe refresh bij elke refresh;
  hergebruik van een al-geroteerde token invalideert alle sessies.
- **Foutformaat:** alle errors conform `docs/API.md` §1.1 — geen ad-hoc JSON.
- **Geen secrets in de repo:** alleen dev-defaults in `application.yml`;
  echte secrets via `.env` (ge-ignored).

## Bouwen & draaien

Shell: **bash (WSL)** — de Windows-JDK/Maven werkt via de scripts:

```bash
bash scripts/run-mvn.sh <service> verify   # unit- + integratie-tests (Testcontainers)
bash scripts/run-mvn.sh <service> spring-boot:run   # losse service (DB via Testcontainers/lokaal)
docker compose up --build                  # standalone, vanuit de servicedir (service + eigen datastores)
```

De volledige stack (alle services + datastores) staat in `../infra`:
`cd ../infra && docker compose up --build -d`. Daarvoor eerst
`java ../scripts/GenerateKeys.java` (RS256 dev-keys) en `cp .env.example .env`.

## CI

`.github/workflows/ci.yml` doet alleen **linting + tests**: één job per
service (patroon van de voorbeeldrepo `apt-microservice-poc`, aangepast aan
deze stack) — checkout, Temurin JDK 21, `mvn -B verify` (Checkstyle +
unit-/integratietests). Elke service heeft daarnaast een eigen Docker-workflow
(`.github/workflows/<service>.yml`) die — alleen als CI op `main`/`master`
geslaagd is — een `gate`-job draait: bouwen gebeurt alleen als de
service-map (of die workflow zelf) is gewijzigd t.o.v. de ouder-commit, of
als er nog geen `:latest`-image in GHCR staat. De build pusht de multi-arch
image (linux/amd64 + linux/arm64) naar **GitHub Packages**
(`ghcr.io/<owner>/<repo>/<service>`, tags `latest` en `sha-<sha>`;
mail-service als `.../mail`, zoals `infra/docker-compose.prod.yml` verwacht).
Daarnaast valideert een `compose-config`-job de infra-composebestanden.

## Agent Readiness

Per service is `@kodus/agent-readiness` gedraaid vanuit de service-map
(badges en pillar-tabellen staan in de service-README's). Op
2026-12-20 zijn 5 services **level 5** en 3 services **level 4** (met `--ai`, lokale LLM-router).
De meting is per service-map in isolatie: repo-brede voorzieningen zoals
de CI-workflow en `AGENTS.md` leven op root en worden daar niet gezien.

## Documentatie

| Bestand | Inhoud |
|---|---|
| `../docs/API.md` | API-contract (bron van waarheid) |
| `../AGENTS.md` | Instructies voor AI-agents |
| `AI_use.md` | Traceerbaar AI-gebruik, backend-extractie uit de root-`AI_use.md` |
| `<service>/README.md` | Per-service: endpoints, variabelen, secrets, readiness-badge |
