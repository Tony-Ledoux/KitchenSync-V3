# AGENTS.md — instructies voor AI-agents

Deze repository is de KitchenSync-app: Spring Boot 4 microservices + Flutter-frontend.
Lees dit bestand vóórdat je code wijzigt.

## Bronnen van waarheid (volgorde)

1. `docs/API.md` — het API-contract. **Altijd hier eerst naartoe** als je een endpoint
   aanpakt; pas het contract en de code tegelijk aan.
2. `AI_use.md` — log je AI-werk hier per feature (zie daarvoor het formaat in het bestand).
3. `README.md` — architectuur + draainstructies.

## Hardnekkige regels (breuk = review-faal)

- **Tenancy:** elke query/schrijfstelling in de services filtert op `householdId`.
  Tenant-context komt **alleen** uit de gateway-headers (`X-User-Id`, `X-Household-Id`,
  `X-Household-Role`) — nooit uit de request-body. Buiten-jouw-tenant = `404`.
- **Token-strippen:** services zien nooit `Authorization`; de gateway verwijdert hem.
  De refresh-call (`POST /auth/refresh`) is intern, nooit publiek routebaar.
- **Refresh-rotatie + reuse-detectie:** nieuwe refresh bij elke refresh; hergebruik van een
  al-roterede token invalideert alle sessies van die user+huishouden.
- **Geen secrets in de repo:** geen LLM-keys, geen DB-passwords, geen PEM-keys.
  Env-vars met dev-defaults mogen in `application.yml`; echte secrets alleen via `.env` (ge-ignored).
- **Foutformaat:** alle errors in het formaat uit `docs/API.md` §1.1 — geen ad-hoc JSON.
- **Frontend:** API-calls alleen via serviceklassen; server-URL uit één centrale `ApiConfig`.

## Toolchain

- **Backend:** JDK 21 (Eclipse Temurin), Maven 3.9. Spring Boot **4.0.10**,
  Spring Cloud **2025.1.5** — let op: Gateway 5.x config staat onder
  `spring.cloud.gateway.server.webflux.*` (niet `spring.cloud.gateway.*`),
  en de web-starter heet `spring-boot-starter-webmvc` (niet `-web`).
- **Tests:** unit (JUnit 5 + Mockito/AssertJ) + integration (Testcontainers, echte
  Postgres/Mongo). Nieuwe code zonder test = niet compleet.
- **Docker:** één gedeelde `backend/Dockerfile` met `--build-arg MODULE=<naam>`.
- **Frontend:** Flutter/Dart; afbeeldingen via `image_picker` + compressie (≤8MB, JPG/PNG).

## Bouw & draaien

```bash
cd backend/<service> && mvn verify             # per service (7 onafhankelijke modules, géén root pom)
cd infra   && docker compose up --build -d     # volledige stack (netwerken: kitchensync-internal / kitchensync-edge)
./scripts/generate-keys.sh                     # RS256 dev-keys (infra/keys/)
```

Docker: context is de **modulemap**; `backend/Dockerfile` is het gedeelde buildfile
(zie `build.file` in de compose).

## Definities van done (per feature)

- Endpoint in `docs/API.md` + implementatie + tenancy-check + tests (unit of integration)
- Foutcodes conform het contract
- Entry in `AI_use.md` (wat AI, wat mens)
- `mvn verify` groen
