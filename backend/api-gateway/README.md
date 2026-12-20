# api-gateway

[![Agent Readiness — Level 5 · 95%](https://img.shields.io/badge/Agent%20Readiness-Level%205--95%25-brightgreen)](https://github.com/kodustech/agent-readiness)

De enkele ingang van de applicatie. **Spring Cloud Gateway 5 (WebFlux)** op
`:8080`. Roost naar de zes publieke services, verifieert de **RS256**
access-token met de **publieke** key, **stript** het token en vervoert de
identiteit als headers (`X-User-Id`, `X-Household-Id`, `X-Household-Role`).

## Kerngedrag

- **Unsecure routes** (zonder token): `POST /auth/register`,
  `POST /auth/login`, de wachtwoord-reset-flow (`/auth/password-reset/request`,
  `/confirm`, `/verify-code`, `GET …/{token}/status`) en de
  e-mailwijzigings-flow (`POST /auth/email-change/{confirm,verify-code}`,
  `GET …/{token}/status`). `POST /auth/invitations/accept` is sinds v0.1.17
  **geauthenticeerd** (de aanroeper komt uit `X-User-Id`), en
  `POST /auth/me/email-change` ook. `POST /auth/refresh` is **nooit** publiek
  routeerbaar (404).
- **Transparent refresh**: is de access-token verlopen maar de signature
  geldig, dan roept de gateway intern `POST auth-service/auth/refresh` aan.
  De service roteert de refresh-token; de nieuwe access + refresh gaan
  terug in response-headers (`X-Access-Token` / `X-Refresh-Token`).
- **Reuse-detectie**: een al-rotated refresh die opnieuw komt → alle sessies
  van die user+huishouden vallen weg, `401 SESSION_COMPROMISED`.
- **Rate limiting**: in-memory fixed window per user (fallback per IP),
  `429 + Retry-After`, response-header `X-RateLimit-Remaining`.
- **SSE**: géén `response-timeout` instellen — in SCG 5.x is een gezette waarde
  (ook `0s`) een harde deadline op de volledige response; afwezig = onbeperkt,
  zodat de boodschappenstream open mag blijven.
- **CORS** (alleen lokale browser-testing): origins uit
  `gateway.cors.allowed-origins`, headers incl. `X-Refresh-Token` en
  `X-Request-Id` (AI generate/cancel), exposed headers
  `X-Access-Token`, `X-Refresh-Token`, `Retry-After`.

## Routes

| Prefix | Doel |
|---|---|
| `/auth/**` | auth-service :8081 |
| `/recipes/**` | recipe-service :8082 |
| `/planning/**` | planning-service :8083 |
| `/stock/**` | stock-service :8084 |
| `/files/**` | file-service :8085 |
| `/ai/**` | ai-service :8086 |

`mail-service` (:8087) wordt **niet** gerouteerd — alleen intern bereikbaar
(API.md §9).

## Bouwen & draaien

```bash
bash scripts/run-mvn.sh api-gateway verify   # unit-tests (mock auth-client)
docker compose up --build  # standalone gateway (publieke key uit infra/keys)
```

| Onderdeel | Port |
|---|---|
| api-gateway | 8080 |

## Variabelen

| Env | Default | Omschrijving |
|---|---|---|
| `AUTH_URI` … `AI_URI` | `http://localhost:808x` | Doel-URIs per service |
| `AUTH_REFRESH_URL` | `http://auth-service:8081/auth/refresh` | Intern refresh-endpoint |
| `JWT_PUBLIC_KEY` / `JWT_PUBLIC_KEY_FILE` | — | PEM **publieke** key (alleen verificatie) |
| `RATE_LIMIT_RPM` | `120` | Requests per minuut per user |
| `CORS_ALLOWED_ORIGINS` | `http://localhost:3000,http://127.0.0.1:3000` | Toegelaten browser-origins |

## Secrets

Alleen de **publieke** key (niet-secret, mag in de repo). De private key zit
uitsluitend in auth-service.


## Gebruik

De gateway heeft zelf geen domein-endpoints: hij verifieert het
access-token (RS256), stript `Authorization`, zet de tenant-headers en
routeert door. Health-check en routes-overzicht zijn direct bereikbaar:

```bash
curl http://localhost:8080/actuator/health
curl http://localhost:8080/actuator/gateway/routes

# Downstream via de gateway, met access-token:
curl http://localhost:8080/auth/me -H "Authorization: Bearer <access-token>"
curl http://localhost:8080/recipes -H "Authorization: Bearer <access-token>"
```

Bij een verlopen access-token voert de gateway zelf de interne
`POST /auth/refresh` uit (refresh-rotatie + reuse-detectie in
auth-service) en stuurt het request door met een nieuw token.

## Bijdragen

Werk in een branch en open een pull request — `main`/`master` is een
protected branch; directe pushes zijn niet toegestaan en de CI
(lint + tests) moet groen zijn vóór merge. Volledige richtlijnen:
[`CONTRIBUTING.md`](CONTRIBUTING.md). Voor een wijziging geldt:
endpoint in `docs/API.md` + implementatie + tenancy-check + test.

## Agent Readiness

[![Agent Readiness — Level 5 · 95%](https://img.shields.io/badge/Agent%20Readiness-Level%205--95%25-brightgreen)](https://github.com/kodustech/agent-readiness)

Gemeten op **2026-12-20** met `@kodus/agent-readiness` (via `npx`), vanuit
deze service-map:

```bash
npx @kodus/agent-readiness . --no-web --format json
```

Met `--ai` (lokale LLM-router, model `muse-glimmer-1.5-30b`):
de 4 AI-criteria worden beoordeeld door het model; `bundle-analysis`
blijft onmogelijk voor Java. Resultaat: **level 5, 35/37 checks (95%)** —
maximaal level. Het enige falende criterium is `bundle-analysis`
(alleen webpack/size-limit; voor Java zinloos).

| Pillar | Score |
|---|---|
| Style & Linting | 5/6 (83%) |
| Testing | 6/6 (100%) |
| Documentation | 8/8 (100%) |
| Dev Environment | 4/4 (100%) |
| CI/CD | 6/6 (100%) |
| Code Health | 1/2 (50%) |
| Security | 5/5 (100%) |

Let op: de meting gebeurt in **isolatie per service-map**. De repo-brede
CI (`.github/workflows/ci.yml`), `AGENTS.md` (AI-context) en de
test-infrastructuur leven op repo-root en worden hier dus niet gezien —
de score is een ondergrens voor de service als zelfstandige repo, geen
oordeling over de KitchenSync-stack als geheel. De tool herkent het
test-framework hier overigens niet (de tests draaien via Maven/JUnit, maar
dat patroon wordt niet als test-framework-config geteld).
