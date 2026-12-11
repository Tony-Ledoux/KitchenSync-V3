# AI_use.md — traceerbaar AI-gebruik

Hoe dit bestand te lezen: per **feature** (niet per sessie) loggen we welke AI-stappen zijn
gebruikt, met welk tool/agent, wat er is geproduceerd, en wat **menselijk** is besloten/geschreven.
Doel: een beoordelaar kan per feature zien wat AI heeft gedaan en wat menselijke inbreng was.

Conventies:
- Datum = dag waarop het werk plaatsvond.
- "AI" = code/tekst die door een AI-agent is gegenereerd of bewerkt.
- "Mens" = beslissing of code die door de mens is genomen/geschreven (ook: afkeuren/aanpassen van AI-output).

---

## Feature 0 — Ontwerp & beslissingen (2026-12-10 → 2026-12-11)

**AI (OpenCode/Qwen):**
- Architecture-voorstel: 5 services + gateway, tenancy-model, DB-toewijzing (Mongo vs SQL),
  bounded-context-analyse van de servicesplit (incl. afgekeurd alternatief: 1 catalogus-service).
- Grill-ronde over: thema, rollen, hosting, JWT-algoritme, refresh-rotatie, kookflow,
  ratings + allergenen, foto's, mailpit, LLM-proxy.
- Opstellen van het usecase-overzicht (A1–A13, R1–R9, P1–P12, S1–S9, F1–F4, G1–G5).
- Opschrijven van `docs/API.md` v0.1 (compleet contract).

**Mens (beslissingen, niet door AI voorgesteld):**
- Thema: huishouden-kookapp (recepten, maaltijdplanning, inventaris, boodschappen).
- Multitenancy = huishouden; M:N gebruikers↔huishoudens; kindprofielen zonder login.
- RS256, refresh-rotatie **met reuse-detectie**, gateway-managed refresh ("auth-service
  wordt niet meer aangeroepen eens ingelogd").
- Eigen auth-service (geen GCP/Keycloak).
- Foto's: RustFS, eigen file-service, galerij per recept.
- Mailpit voor SMTP.
- LLM: backend-proxy, BYO-key, model-keuze via server-lijst (geen free text).
- Hosting: lokale PC + tunnel (geen VPS).
- Alleen rate-limiting als extra; géén K8s/Prometheus.

---

## Feature 1 — Repo-scaffold & build (2026-12-11)

**AI (OpenCode/Qwen):**
- 7 onafhankelijke Spring Boot 4.0.10-services (Spring Cloud 2025.1.5 voor de gateway,
  Java 21) — elk met eigen standalone pom, bewust **zonder** root pom.
- Per service: `application.yml` met env-overwritable config, smoke-test, eigen
  `Dockerfile` (build-context = servicedir), eigen `docker-compose.yml` (standalone
  dev-stack) en eigen `README.md`.
- `infra/docker-compose.yml` (3× Postgres 16, Mongo 8, RustFS 1.0.7, Mailpit) op eigen
  netwerken (`kitchensync-internal` / `kitchensync-edge`) + `.env.example`.
- `scripts/GenerateKeys.java` (RS256 keypair, OS-agnostic — pure JDK, geen openssl/bash nodig).
- GitHub Actions: `build+test` (per module), `docker-images` (matrix), `compose-config`.
- `AGENTS.md`, `README.md`, dit bestand.

**Mens:**
- Keuze Spring Boot 4 (versie 4.0.10 geverifieerd op Maven Central; Gateway 5.x property-naming
  gecontroleerd via de `spring-configuration-metadata.json` uit de publicatie).
- Strenge instructie: géén root pom (onafhankelijke modules) en compose op eigen netwerken.
- Goedgekeurde structuur (zie Feature 0).

**Status:** scaffold — smoke-tests; echte unit + integration tests volgen per feature (Testcontainers).

---

## Feature 2 — CORS op de gateway (2026-12-11)

**AI (OpenCode/Qwen):**
- `CorsConfig` + `CorsProperties` in `api-gateway` (prefix `gateway.cors`), gebaseerd op
  Spring's reactieve `CorsWebFilter` — de servlet-`CorsFilter` is niet bruikbaar op de
  WebFlux-classpath.
- Bugfix `pom.xml`: `spring-boot-starter-webflux` ontbrak (niet meer transitief mee via
  `spring-cloud-gateway-server-webflux`); zonder dit draaide de gateway niet.
- Bugfix `CorsFilterTest`: preflight-test veronderstelde dat de gateway de volledige
  allowed-headers-lijst terugstuurt; Spring *echoot* de gevraagde headers. Test aangepast
  om `authorization, x-refresh-token, x-llm-api-key` te vragen (niet-toegestane header → 403).
- `application.yml`: `gateway.cors.*` met env-overwritable `CORS_ALLOWED_ORIGINS` /
  `CORS_MAX_AGE`; allowed-headers dekken `Authorization`, `X-Refresh-Token` en de
  BYO-LLM-headers; exposed-headers dekken `X-Access-Token` / `X-Refresh-Token` /
  `Retry-After`.
- `CorsFilterTest` (WebTestClient, RANDOM_PORT): preflight geaccepteerd/afgezet
  per origin, expose-headers-check, simple-request-headers.
- `docs/API.md §9` CORS-paragraaf.

**Mens:**
- Beslissing: CORS alleen voor lokale browser-testing (Flutter-web/API-tooling);
  native clients sturen geen `Origin`. `allowCredentials=false` (header-auth, geen cookies).

**Status:** `mvn verify` groen op `api-gateway`.

---

## Feature 3 — Frontend: login + instellingen (visueel) (2026-12-11)

**AI (OpenCode/Qwen):**
- `lib/`-structuur per instructie: `data/` (API), `models/` (datamodels), `pages/` (schermen),
  `widgets/` (gedeeld).
- `data/api_config.dart` — **één centrale ApiConfig** (AGENTS.md-rule "server-URL uit één
  centrale ApiConfig"): gateway-URL (default `http://localhost:8080`), validatie,
  normalisatie, persistentie via `shared_preferences`.
- `models/user.dart` — `User`, `Household`, `HouseholdRole`; velden volgen API.md §3
  zodat de koppeling later 1-op-1 kan.
- `pages/login_page.dart` — inloggen/registreren (visueel), Nederlandse validatiefouten,
  wachtwoord-toggle, ⚙️-knop → instellingen **vóór** aanmelden.
- `pages/settings_page.dart` — bereikbaar vóór én na aanmelden. **Verbinding**-sectie
  (altijd): gateway-URL bewerken + `GET /actuator/health`-test. Account/Huishouden/Sessie
  alleen ingelogd (visueel — endpoints uit API.md §3 volgen met de koppeling).
- `widgets/`: `AppTextField`, `AppButton` (loading-state), `AppAvatar` (initialen-vallback),
  `SettingsSection`/`SettingsTile`.
- 8 widget-tests (validatie, modus-wissel, flow inlog→instellingen→uitloggen,
  URL-editor geldig/ongeldig, persistentie herlaad).

**Mens:**
- Keuze structuur `data / models / pages / widgets` + instructie "code mooi verdelen per scherm".
- "Eerst visueel, nog geen API-koppeling" — daarna: "settings-page bereikbaar vóór aanmelden,
  zet backend URL" (server-URL instellen vóór login, health-check op gateway).

**Status:** `flutter analyze` schoon, `flutter test` 8/8 groen. API-koppeling volgt.

---

## Feature 4 — auth-service: huishoudendomein (2026-12-11)

**AI (OpenCode/Qwen):**
- Domein: `Invitation` (PENDING/ACCEPTED/REVOKED, 256-bit token, TTL 72h),
  `ChildProfile` (naam, geboortedatum, allergenen, `scheduleRef`), repos + cascade-methods
  op `MembershipRepository` / `RefreshSessionRepository`.
- `TenancyGuard`: niet-lid van het **doel**-huishouden → 404 (anti-lek), lid maar
  onvoldoende rol → 403. Rollenplicht beoordeelt de service op de URL, niet op de
  active-sessie-header (user mag in huishouden B werken terwijl A actief is).
- `HouseholdService`: ledenoverzicht (OWNER eerst), lid-verwijderen
  (elke lid mag zichzelf; eigenaar niet → 409 "eerst transfer-owner"), atomaire
  owner-overdracht (één transactie, doel geen lid → 409), huishouden cascade-delete
  (`HouseholdCascadeClient` → per zusterservice `DELETE {base}/internal/households/{id}`,
  best-effort via `CASCADE_BASE_URLS`).
- `InvitationService`: aanmaken (al-lid → 409) + e-mail via Mailpit (best-effort —
  SMTP-storing laat de aanmaak niet mislukken), lijst openstaande, intrekken (gebruikt → 409),
  acceptatie met de "nooit dupliceren"-regel: 404 onbekend/introkken · 410 verlopen ·
  409 al gebruikt/al lid · 400 wachtwoord-regels · bestaand account → alleen koppelen ·
  nieuw account + lidmaatschap in één transactie. Retour = login-payload
  (`AuthService.issueForUser` gedeeld met `/auth/login` + `/auth/switch`).
- `ChildProfileService`: CRUD per huishouden (buiten-huishouden → 404).
- Controllers: `HouseholdController` (alle `/auth/households/{id}/...`),
  `InvitationController` (publieke `/auth/invitations/accept`).
- `HouseholdIntegrationTest`: 12 integratietests (Testcontainers/Postgres) over rollen,
  uitnodigingen-acceptatie-regels, kindprofielen en cascade-delete.
- Docs: `docs/API.md` (accept-retour = login-payload; changelog 0.1.1), auth-service
  `README.md` (endpoint-lijst + `INVITATION_TTL`/`CASCADE_BASE_URLS`).

**Mens:**
- Instructie: "ga verder met de implementatie van de auth-service" — scope bepaald door
  het contract (API.md §3) vs. wat er al bestond; de bovenste afbakening (welke endpoints
  nu, cascade als best-effort) volgt uit bestaande beslissingen uit Feature 0.

**Status:** `mvn verify` groen op `auth-service` (25 tests: 13 auth-flow + 12 huishoudendomein).

---

## Feature 5 — gateway: auth-flow operationeel (2026-12-11)

**AI (OpenCode/Qwen):**
- Diagnose van 5 falende `AuthFlowGatewayTest`-tests (de gateway had al code, maar
  draaide niet):
  - `RefreshClient.refresh()` riep `block()` aan op de WebFlux-event-loop →
    `IllegalStateException` → 500 op elke refresh-poging.
  - `httpclient.response-timeout: 0s` in `application.yml`: SCG 5.x'
    `NettyRoutingFilter` past **elke** gezette waarde als deadline op de volledige
    response toe — `0s` = onmiddellijk `504 Gateway Timeout` (bytecode van
    `spring-cloud-gateway-server-webflux 5.0.5` gecontroleerd: `ifnull`-skip pas bij
    `null`). De oude `0` = "onbeperkt"-semantie bestaat in 5.x niet.
  - Test-stub (`com.sun.net.httpserver`): lekte het request-body niet (keep-alive) en
    echoedde de headers als string (`Headers` is `Iterable`, geen `Map` → JSON-array),
    waardoor de strippen-assertie op een NPE uitkwam.
- `RefreshClient.refresh()` → reactief: `Mono<Outcome>`, fouten als signaal;
  `AuthWebFilter` componeert met `flatMap` + `onErrorResume(GatewayAuthException)`
  zodat de contract-foutvorm (§1.1) op de refresh-paden behouden blijft.
- `application.yml`: `response-timeout` verwijderd (afwezig = onbeperkt → SSE-streams
  blijven open, oorspronkelijke intentie); commentair over de SCG 5.x-semantiek.
- `X-RateLimit-Remaining`-header (API.md §9 beloofde deze, gateway leverde hem niet):
  `FixedWindowRateLimiter.Result` krijgt `remaining`, `RateLimitWebFilter` zet de
  header (ook `0` op de 429).
- Tests: `AuthFlowGatewayTest`-stub draait body + echoed als JSON-object +
  case-insensitieve header-checks (sun.net.httpserver normaliseert namen naar
  lowercase); `RateLimitGatewayTest` dekt `X-RateLimit-Remaining` (aflopend + 0 op 429).
- Docs: `docs/API.md` §9 SSE-bullet gecorrigeerd (contract en code tegelijk, AGENTS.md)
  + changelog 0.1.2; gateway `README.md` (SSE-bullet, env-tabel, `AUTH_REFRESH_URL`-default).

**Mens:**
- Instructie: "continue with bringing the gateway up to the auth-service implementation"
  — scope = de bestaande contracten (API.md §2.2 gateway-managed refresh, §9 gateway-gedrag)
  vs. wat daadwerkelijk werkte; de bestaande gateway-code was uit een eerdere sessie en
  ongetest faalend, geen nieuw ontwerp.

**Status:** `mvn verify` groen op `api-gateway` (21 tests: auth-flow, CORS, rate-limiting, limiter-unit).

---

## Feature 6 — Mockito self-attach-warning weghalen (2026-12-11)

**AI (OpenCode/Qwen):**
- Diagnose: `mvn verify` toonde "Mockito is currently self-attaching to enable the
  inline-mock-maker … this will no longer work in future releases of the JDK".
  Mockito 5.20 (BOM) kan dus een Java-agent zijn: `Premain-Class:
  org.mockito.internal.PremainAttach` in het jar-manifest (geverifieerd).
- Alle 7 `pom.xml`'s (api-gateway + de 6 services): `maven-surefire-plugin`-config met
  `<argLine>-javaagent:${settings.localRepository}/org/mockito/mockito-core/${mockito.version}/…jar</argLine>`
  — versie komt uit de spring-boot-starter-parent BOM, dus geen versie-dubbeling.
- **AGENTS.md** (Toolchain) met de oplossing + reden + snippet, zodat elk later
  opgetrokken service dit standaard krijgt (gebruiker-instructie).
- Verificatie: `mvn verify` groen op **alle 7** services, waarschuwing verdwenen.

**Mens:**
- Instructie: "los volgende waarschuwing op … bewaar de oplossing in agents.md want je
  zal dit nog tegenkomen" — de oplossing is dus bewust in AGENTS.md geparkeerd,
  niet alleen in de pom's.

**Status:** `mvn verify` groen op alle 7 modules; Mockito-warning opgeheven.
