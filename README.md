# KitchenSync-V3

Huishouden-app: recepten (globale catalogus + eigen), maaltijdplanning met aanwezigheid,
inventaris per opslaglocatie (ijskast / diepvriezer / kast) met vervaldata, boodschappenlijst
met live-updates (SSE) en AI-gebruik (planningsvoorstel + recept-generatie,
LLM-instelling per huishouden — de eigenaar beheert, alle leden gebruiken).
Eén user kan lid zijn van meerdere huishoudens; elk huishouden heeft gezamenlijke kindprofielen
(geen eigen login) met allergenen en weekroosters.

## Architectuur

```
[Flutter-app op telefoon] ──HTTPS (tunnel)──► api-gateway (:8080)
  • Spring Cloud Gateway 5 (WebFlux)
  • RS256 JWT-verificatie (publieke key) → token strippen → headers:
    X-User-Id · X-Household-Id · X-Household-Role
  • Transparent refresh bij verlopen access token (roterend refresh-token,
    reuse-detectie → sessie-compromised)
  • In-memory rate-limiting · SSE-vriendelijke timeouts

  ├─ auth-service     (Postgres)  accounts · huishoudens (tenants) · lidmaatschap ·
  │                               kindprofielen · uitnodigingen (e-mail) · JWT-issue
  ├─ recipe-service   (MongoDB)   allergen-masterlist · productcatalogus (30×10, seed) ·
  │                               globale receptcatalogus (seed) ·
  │                               huishouden-recepten (fork + herkomstlink) · foto-galerij
  ├─ planning-service (Postgres)  weekplan · aanwezigheidsroosters · meal-ratings ·
  │                               boodschappenlijst + SSE · AI-voorstel-context
  ├─ stock-service    (Postgres)  opslaglocaties · inventaris (catalogus óf custom) ·
  │                               restjes · consume-boeking
  ├─ file-service     (RustFS)    media-upload/download (JPG/PNG ≤8MB) · tenant-check op pad
  ├─ ai-service                   LLM-proxy: /models · /suggest-menu · /generate-recipe
  │                               (OpenAI-compatibel, key per huishouden, JSON-validatie)
  └─ mail-service                 dunne SMTP-relay: POST /mail/send — intern-only,
                                  géén gateway-route; auth-service mailt hier via

  infra: 3× postgres:16 · mongo:8 · rustfs:1.0.7 · mailpit (SMTP :1025, inbox :8025)
```

**Tenancy:** elk huishouden is een tenant. Elke resource draagt `householdId`; services
ontvangen tenant-context alleen via gateway-headers; buiten-jouw-tenant = 404.

**Authorisatie:** OWNER/MEMBER per huishouden (atomair transferbaar, nooit zonder owner);
server-side gecontroleerd door de services.

## Repository-indeling

| Pad | Inhoud |
|---|---|
| `docs/API.md` | **API-contract — bron van waarheid** voor frontend én backend |
| `backend/` | 8 onafhankelijke Spring Boot-services — elk met eigen `pom.xml`, `Dockerfile`, `docker-compose.yml` en `README.md` |
| `frontend/` | Flutter-app |
| `infra/` | `docker-compose.yml`, `.env.example` |
| `scripts/` | `GenerateKeys.java` (RS256 dev-keypair, OS-agnostic: `java scripts/GenerateKeys.java`) · `e2e-code-reset.sh` (E2E wachtwoord-reset met code + e-mailbinding, bash — OS-agnostic) |
| `AI_use.md` | Traceerbaar AI-gebruik per feature |
| `AGENTS.md` | Instructies voor AI-agents (agent-readiness) |

## Snel starten

Vereist: JDK 21, Maven 3.9, Docker.

```bash
# 1. Dev-keys + env  (OS-agnostic: pure-Java, vereist alleen een JDK)
java scripts/GenerateKeys.java
cp infra/.env.example infra/.env

# 2. Stack (bouwt images + start 14 containers)
cd infra
docker compose up --build -d

# 3. Alleen een service (zonder compose) voor development
cd backend/auth-service
mvn spring-boot:run                          # DB via Testcontainers of lokaal

# 4. Tests (unit + integration via Testcontainers) — per service
cd backend/auth-service && mvn verify        # (idem voor de andere 7 modules)
```

## Poorten (dev)

| Service | Poort |
|---|---|
| api-gateway | 8080 |
| auth-service | 8081 |
| recipe-service | 8082 |
| planning-service | 8083 |
| stock-service | 8084 |
| file-service | 8085 |
| ai-service | 8086 |
| mail-service (intern, géén gateway-route) | 8087 |
| rustfs (S3 / console) | 9000 / 9001 |
| mailpit (SMTP / inbox) | 1025 / 8025 |
| postgres ×3 | 15432–15434 (host) |
| mongodb | 127017 (host) |

## Demo-flow (telefoon)

1. Gateway-url instellen in het app-instellingsscherm (tunnel-URL).
2. Huishouden aanmaken → uitnodiging versturen → link opslaan in Mailpit-inbox (:8025).
3. Recept forken/plannen → "koken starten" → voorraad afvinken → GEDAAN → raten.
4. Restjes bewaren → terug te vinden in de inventaris en in missing-items.
5. Boodschappenlijst in twee app-schermen live updaten (SSE).
6. AI: "voorstel een menu voor deze week" en "genereer een recept" (LLM-instelling per huishouden).

## Secrets

Er staan **geen** secrets in de repository. `infra/.env` en `infra/keys/` zijn git-ge-ignored;
`.env.example` en de keygen-script zijn de template. LLM-keys worden per huishouden
AES-256-GCM-versleuteld opgeslagen op de ai-service en nooit naar een client
teruggegeven (API.md §8).
