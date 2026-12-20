# api-gateway — context voor AI-agents

Enige ingang van de stack: RS256-verificatie, token-strippen, tenant-headers, refresh-rotatie. Spring Boot 4 (JDK 21, Maven 3.9), één onafhankelijke service in de
KitchenSync-backend. Het API-contract staat in `../../docs/API.md` (bron
van waarheid) — pas dat en de code tegelijk aan. Repo-regels:
`../../AGENTS.md`; build-instructies: `README.md`.

## Structuur

- `src/main/java/be/kitchensync/gateway/` — `web/` (controllers), `service/`,
  `domain/`, `repository/`, `client/` (downstream-calls), `config/`.
- `src/test/java/` — unit- en integratietests (Testcontainers).
- `src/main/resources/application.yml` — configuratie met env-vars
  (documentatie: `.env.example`).
- `Dockerfile` — multi-stage build (Maven → Temurin JRE, non-root).

## Werkwijze

- Bouwen/testen: `bash scripts/run-mvn.sh api-gateway verify` of `./mvnw verify`
  (Checkstyle is gebonden aan `verify` en moet groen blijven).
- **Tenancy:** elke query/schrijfopdracht filtert op `householdId`.
  Tenant-context komt alleen uit de gateway-headers (`X-User-Id`,
  `X-Household-Id`, `X-Household-Role`) — nooit uit de request-body.
  Buiten-jouw-tenant = `404`.
- Services zien nooit `Authorization`; de gateway stript die.
- Foutformaat conform `docs/API.md` §1.1 — geen ad-hoc JSON.
- Geen secrets in de repo; alleen dev-defaults in `application.yml`.
- Nieuwe env-vars ook in `.env.example` en `README.md` zetten.
