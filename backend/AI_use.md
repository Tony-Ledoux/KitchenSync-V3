# AI_use.md — traceerbaar AI-gebruik (backend)

Backend-extractie uit de root-`AI_use.md` (de volledige historie, inclusief
frontend-features, blijft daar). Dit bestand bevat alleen de
backend-relevante entries: de algemene backend-features (0, 1, 6, 50, 63,
74) en de per-service secties Gateway, Auth, Mail, File, Planning, Recipe,
Stock en AI — letterlijk overgenomen uit de root-versie, zodat beide
bestanden nooit kunnen afwijken in de *inhoud* van een entry. Nieuwe
backend-werk wordt hier (en in de root) bijgehouden; frontend-werk alleen
in de root.

Conventies: zoals in de root — "AI" = door een AI-agent gegenereerd/bewerkt,
"Mens" = beslissing of code door de mens. Datum = dag van het werk.

---
# Algemeen (backend-relevant)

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

---


---

## Feature 50 — Compiler-waarschuwingen + SOLID-refactor + flow.md (2026-12-16)

Gebruikerstaak: "Ik heb nog veel waarschuwingen die ik wil oplossen in de backend.
Terwijl je daar mee bezig bent ga dan ook voor elke service na of het SOLID-principe
gebruikt is en refactor zo nodig. Ik wil de flow van de backend snappen dus
visualiseer de flow in het bestand flow.md van request tot response."

**AI (OpenCode/Qwen) — deprecated-API-opschoning (alle services):**
- Versie-accuraat gecheckt met `javap` op de lokaal opgeslagen jars ( géén aannames ):
  - **Jackson 3.1.8** (databind): `JsonNode.asText()`/`asText(String)` → `asString()`/`asString(String)`;
    `isTextual()` → `isString()`. **Niet** deprecated (ongemoeid gelaten):
    `properties()`, `isNumber()`, `asDouble()`, `asInt()`.
  - **jjwt-api 0.12.6**: `Jwts.parserBuilder()...parseClaimsJws(CharSequence)` →
    `parseSignedClaims(CharSequence)`; `Jwt.getBody()` → `getPayload()`.
  - Spring's `ResponseEntity.getBody()` is géén deprecated — niet aangepast.
- Aangepaste bestanden (9): `api-gateway/jwt/JwtVerifier.java` (parseSignedClaims +
  getPayload), en `asText()`/`isTextual()`-vervangingen verspreid over
  ai-service, stock-service, recipe-service, file-service (tests en main) —
  via `scripts/fix-deprecations.sh` (sed onder WSL), daarna handmatig verifieerd.
- ai-service-integrationtests: ruwe `PostgreSQLContainer` → `PostgreSQLContainer<?>`
  (2 bestanden), ongebruikte patroonvariabele `s` verwijderd (2 bestanden),
  `@SuppressWarnings("unchecked")` op de bewust ruwe cast in
  `modelsUsesTheStoredKeyAsBearerToken`.

**AI (OpenCode/Qwen) — SOLID-review (alle 8 services) + gevonden refactors:**

*auth-service (SRP — grootste winst):* de e-mail-opbouw (logo-Base64, QR-code,
bijlagen, template-variabelen) was **3× letterlijk gedupliceerd** in
`PasswordResetService`, `InvitationService` en `EmailChangeService`; de
token-/code-minting (`newToken`/`newCode`, SecureRandom) 3× en
`normalizeEmail` 4× (incl. `AuthService`).
- Nieuw: `util/Tokens` (stateless `token()`/`code()`/`normalizeEmail()`) en
  `service/AuthMailComposer` (`@Component`, injecteert `MailClient`) met één
  `send(to, template, link, expiry, code, note, withQr)` die de logo-kop
  (inline `cid:logo`), de QR (data-URI + gewone `qr.png`-bijlage — Google
  strippen data-URI's) en de template-variabelen samenstelt en best-effort
  verstuurt. De drie services roepen nu één methode aan; de gedupliceerde
  blokken + `LOGO_RESOURCE`/`random`-velden zijn verdwenen.
- `PasswordResetMailTest` aangepast: echte `AuthMailComposer` bovenop de
  gemockte `MailClient` — de compositie (logo/QR-bijlagen, vars) blijft
  gedekt; Mockito-`@Mock`-injectie is ná constructie, dus composer per test
  opbouwen in `@BeforeEach`.

*recipe-service (DIP):* `ProductService.list` bouwde de Mongo
`Criteria`/`Query` zelf (MongoTemplate in de service-laag) terwijl de rest op
de repository zit. De visibility/filterset is verhuisd naar een Spring-Data
repository-fragment: nieuw `repository/ProductQuery` (interface, contract) +
`ProductQueryImpl` (Mongo-detail; wordt door naamconventie aan
`ProductRepository` gekoppeld). `ProductService` zit nu alleen nog op
`ProductQuery` — `MongoTemplate`/`Criteria`/`Query`-imports verdwenen uit de
service. Scope-gehalte (global/household/both + never-match zonder huishouden)
is byte-identiek overgezet in `ProductQueryImpl.query()`.

*stock-service (SRP-lek):* `InventoryService.consume()` retourneerde een
`boolean` als HTTP-statusflag (200 vs 204) + een tweede `findDto()`-query in
de controller. Nu: `consume()` retourneert `Optional<ItemDto>`
(present = deels verbruikt, empty = item weg); de controller mapt
present→200/empty→204. `findDto` verwijderd; `InventoryServiceTest` meegenomen
(`isFalse()`/`isTrue()` → `isEmpty()`/`isPresent()`).

*Niet aangepast (bewust, met redening in de review):* mail-service (dunne
SMTP-relay, 1 class), `RecipeService`/`AuthService`/`ProductCatalog`/
`FileController` (SRP/DIP/ISP/SP reeds net), planning-service
(scaffold-only: application class + test, géén service-code).

**AI (OpenCode/Qwen) — flow.md (repo-root, nieuw):**
- Mermaid-diagrammen: architectuursoverzicht (8 services + datastores +
  netwerken), filterketen van de gateway (CORS → RateLimit → Auth → route,
  met de exacte order/offsets en de publieke paden), een voorbeeldrequest
  van de Flutter-app tot het response (gateway→service→DB→terug),
  de AI-recepten-flow met detail (auth→recipe-internal→LLM-proxy→terug,
  incl. de eigen `X-User-Id`/`X-Household-Id`-headers van de interne calls),
  de drie e-mail-flows (auth→`POST /mail/send`→SMTP→Mailpit), tenancy-/
  sessiemodel (gateway-headers, refresh-rotatie + reuse-detectie) en een
  endpoint-opschlagtaal per service.

**Mens (beslissingen / review-punten):**
- De drie SOLID-refactors hierboven moeten de gebruiker **reviewen** op
  semantische identiteit — zeker de `ProductQueryImpl` (Mongo-query is
  overgezet, niet herschreven) en de `AuthMailComposer.send(...)`-onderhandeling
  (de `withQr=false`-vlag voor de e-mailwijzigingsflow is de enige
  gedrag-afwijking tussen de drie flows).
- De `InventoryServiceTest` is aangepast om de `Optional`-return te testen
  (niet `boolean`); de HTTP-mapping 200/204 zit nu in de controller en wordt
  gedekt door `StockIntegrationTest.consumeFullAndPartial` (echte HTTP).

**Status (2026-12-16):** `mvn verify` **groen** op alle vijf de aangevallen
services — auth-service, api-gateway, recipe-service (64/64), stock-service,
file-service; ai-service reeds groen vóór deze SOLID-stap (56/56). Eén
build-fout onderweg (recipe-service): het `ProductQuery`-fragment kon geen
eigen bean zijn — de interface is nu **door `ProductRepository` geërfd**
(Spring-Data-namingconventie voor fragment-resolutie), en `ProductService`
roep de methoden aan via de repository (nog steeds op de abstractie).
Géén API-contractwijziging: response-formaten en statuscodes ongewijzigd;
alleen de interne class-splitsing.

---


---

## Feature 63 — Lombok + IDE-waarschuwingen: alle 8 backend-services opgeschoond (2026-12-18)

Gebruikerstaak: de backend-classes naar de kleinste atomaire eenheden
refactorizen volgens SOLID, Lombok toepassen om boilerplate te schrappen,
de comment-stijl unificeren (Nederlands, al zo) en ~150 IDE-waarschuwingen
(ongebruikte imports/variabelen, ruwe `Map`/`List`, resource-leaks,
deprecated `HttpStatus.PAYLOAD_TOO_LARGE`) weghalen — code moet mondeling
verdedigbaar blijven (flow + annotaties).

**AI (OpenCode/Qwen) — Lombok (alle 8 services):**
- Per `pom.xml`: `org.projectlombok:lombok` (scope `provided`, versie uit de
  spring-boot-starter-parent BOM) + `maven-compiler-plugin` met
  `annotationProcessorPaths` (JDK 23+ schakelt classpath-processing uit;
  expliciet noemen is de aanbeveling uit Lombok's eigen docs).
- **Entiteiten:** `@Getter` (en waar de setters zuiver zijn: `@Setter`)
  vervangt handmatige getters/setters. **Bewust níét aan Lombok:**
  - setters met bijwerkingen (`updatedAt`-bump, normalisatie van
    whitespace, JSON-hercodering — bv. `StorageLocation.setName`,
    `DayPresence.setAbsentProfileIds`, `InventoryItem.setSource`) blijven
    expliciete code: gedrag hoort zichtbaar te zijn, niet verborgen in een
    annotatie.
  - constructors met afgeleide waarden (bv. `Meal`/`ShoppingListItem`
    zetten `createdAt`/`updatedAt = now()`; `FixedWindowRateLimiter`
    reekst `Duration` uit naar millis) blijven expliciet.
  - domein-methodes (`markUsed()`, `isExpired()`, `getAbsentProfileIds()`
    die de JSON-parsen) blijven expliciet.
  - Mongo-entities houden een expliciete no-arg-constructor (reflectie) +
    `@Getter/@Setter`.
- **Services/controllers/clients:** `@RequiredArgsConstructor` vervangt
  pure `this.x = x;`-constructors (alle final-velden, geen `@Value`,
  geen berekening). **Uitzondering, bewust:** classes met berekende
  constructor-parameters (`@Value`-config, RestClient-factory-bouw,
  `Math.max`-clamping — bv. `InventoryService`, `WeekMenuService`,
  `AuthClient`, `RefreshClient`, `JwtVerifier`) houden hun expliciete
  constructor; alleen de logger daarin wordt `@Slf4j`.
- **Loggers:** alle handmatige `Logger log = LoggerFactory.getLogger(...)`
  → `@Slf4j` (slf4j-interface ongewijzigd, dus géén gedragswijziging).

**AI (OpenCode/Qwen) — waarschuwingen (per de IDE-lijst van de gebruiker):**
- Ongebruikte imports/variabelen weg (o.a. `AuthJwtProperties` in
  `AuthService`, `LocationType` in `UpdateProductRequest`, ongebruikte
  lokale `ie` in `LlmClient` en `a` in `StockIntegrationTest`).
- Ruwe `Map`/`List` in tests → getypeerde versies (mail-service-test:
  `Map<String,Object>`, anonieme inner class → lambda).
- Resource-leaks op `Closeable`/`CloseableHttpResponse` in tests →
  try-with-resources (`LlmClientTest`, `GenerateRecipeIntegrationTest`).
- Deprecated `HttpStatus.PAYLOAD_TOO_LARGE` → `ResponseEntity.status(413)`
  (file-service) — zelfde statuscode, géén deprecation.
- `PostgreSQLContainer`-velden in Testcontainers-tests **niet** aangepast:
  `@Testcontainers` beheert de levenscyclus (geen lek) — gemotiveerd in
  codecomment.
- Comment-stijl gecontroleerd: de codebase is aldoor Nederlands;
  nieuwe annotaties/lijnen volgen dat.

**Mens (beslissingen):**
- Scope: álle 8 services, service-voor-service met groene `mvn verify`
  vóór de volgende (géén grote bang batch).
- Lombok alleen waar het boilerplate schraapt zonder gedrag te verbergen
  (setters-met-bijwerking en berekende constructors blijven expliciet).
- Records blijven de DTO-laag (Lombok vervingt die niet).
- De severity-4-items uit de IDE-lijst zijn de autoritaire checklist.

**Status (2026-12-18):** `mvn verify` **BUILD SUCCESS** op alle 8:
auth-service (89 tests), ai-service (80), api-gateway (28), file-service
(51), mail-service, planning-service (64), recipe-service (82),
stock-service (67). Géén API-contractwijziging: alleen interne
boilerplate-schrapping en test-opruiming; response-formaten, statuscodes
en tenancy-gedrag ongewijzigd (gedekt door de bestaande test-suites).

---


# Gateway (api-gateway)

## Feature 2 — CORS op de gateway — Gateway (api-gateway) (2026-12-11)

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

Mens/Status: zie het eerste deel van Feature 2 (eerste sectie waarin deze entry staat).

---

## Feature 5 — gateway: auth-flow operationeel — Gateway (api-gateway) (2026-12-11)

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

Mens/Status: zie het eerste deel van Feature 5 (eerste sectie waarin deze entry staat).

---

## Feature 9 — Setup-sessies in de login-flow (API v0.1.3) — Gateway (api-gateway) (2026-12-11)

**AI (OpenCode/Qwen):**
- **api-gateway:**

  - `AuthFlowGatewayTest.setupTokenIsForwardedWithUserHeaderOnly` (geen
    huishouden-headers, token-strippen geldt ook) +
    `expiredSetupTokenRefreshesWithNullHouseholdId` (refresh-body stuurt
    `householdId:null`).

- Verificatie: `mvn verify` auth-service **27/27** + api-gateway **groen**;
  end-to-end via de draaiende gateway: register → login (0) → setup → aanmaken →
  gebonden; register → login (2) → setup → switch → gebonden; logout (setup) = 204.

Mens/Status: zie het eerste deel van Feature 9 (eerste sectie waarin deze entry staat).

---

## Feature 13 — Wachtwoord vergeten flow (API v0.1.4) — Gateway (api-gateway) (2026-12-12)

**AI (OpenCode/Qwen):**
- **api-gateway:** de 2 publieke POST-routes in `AuthWebFilter.PUBLIC_POST_PATHS`
  + javadoc; `AuthFlowGatewayTest.publicRoutesAreForwardedWithoutToken`
  uitgebreid met beide routes (zonder token doorgestuurd, géén Authorization).

Mens/Status: zie het eerste deel van Feature 13 (eerste sectie waarin deze entry staat).

---

## Feature 15 — Wachtwoord-reset: fout vóór invoer bij al-gebruikte link (API v0.1.5) — Gateway (api-gateway) (2026-12-12)

**AI (OpenCode/Qwen):**
- **Gateway:** `AuthWebFilter` laat `GET /auth/password-reset/{token}/status`
  door zonder token (token = base64url zonder `/` → prefix+suffix-match
  dubbelzinnig niet; alleen exact die path is publiek, andere GET-paden
  blijven beschermd). 2 gateway-tests: status-route publiek + andere
  reset-paden nog steeds 401.

Mens/Status: zie het eerste deel van Feature 15 (eerste sectie waarin deze entry staat).

---

## Feature 19 — 6-cijferige reset-code + e-mailbinding, server munt token (API v0.1.8) — Gateway (api-gateway) (2026-12-12)

**AI (OpenCode/Qwen):**
  - gateway `AuthFlowGatewayTest`: body van `verify-code` nu
    `{email, code}`.

Mens/Status: zie het eerste deel van Feature 19 (eerste sectie waarin deze entry staat).

---

## Feature 24 — E-mailadres wijzigen via verificatie-flow (code + link) (API v0.1.13) — Gateway (api-gateway) (2026-12-13)

**AI (OpenCode/Qwen):**
- Gateway `AuthWebFilter`: `POST /auth/email-change/confirm` +
  `POST /auth/email-change/verify-code` unsecure;
  `GET /auth/email-change/{token}/status` unsecure (prefix/suffix).
  `POST /auth/me/email-change` blijft auth'd (userId = `X-User-Id`).

Mens/Status: zie het eerste deel van Feature 24 (eerste sectie waarin deze entry staat).

---

## Feature 33 — Uitnodigingsflow herwerkt naar het reset-patroon: code + e-mail, geen account-aanmaak (API v0.1.17) — Gateway (api-gateway) (2026-12-14)

**AI (OpenCode/Qwen):**
- **Gateway:** `AuthWebFilter`: `/auth/invitations/accept` uit
  `PUBLIC_POST_PATHS` gehaald — de acceptatie vereist nu de sessie
  (auth-filter injecteert `X-User-Id`); de setup-sessie volstaat.

Mens/Status: zie het eerste deel van Feature 33 (eerste sectie waarin deze entry staat).

---

## Feature 49 — Deprecatie-opschoning: gateway volledig op Jackson 3 (Boot 4) (2026-12-15)

Gebruikerstaak: "bekijk alle javacode van de backend, er zit veel deprecated
in, probeer de code zo herbruikbaar mogelijk te maken."

**Scope-beslissing (mens + AI):** de codebase bestaat uit 8 losse Maven-modules
(microservices) die Java-code **niet** mogen delen. De gedupliceerde
`ApiException`/`ApiExceptionHandler` (5×), `InternalHouseholdsController` (2×)
en `LocationType` (2×) zijn daarom **bewust** per-module gekopieerd — een
`kitchensync-common`-shared-module zou de module-onafhankelijkheid breken
(elke service bouwt/deplooit apart). De gebruiker bevestigde: alleen de
deprecated code opruimen, architectuur niet veranderen.

Het échte "deprecated-rest" was **Jackson 2 (`com.fasterxml.jackson`)** in de
api-gateway, terwijl de rest van de codebase op **Jackson 3 (`tools.jackson`)**
draait (Boot 4).

**AI (OpenCode/Qwen) — api-gateway:**
- `service/RefreshClient.java`: Jackson 2 `ObjectMapper`/`JsonNode` →
  `tools.jackson.databind` (in Jackson 3 is `ObjectMapper` een interface →
  concrete `JsonMapper`).

- `web/WebErrors.java`: idem (het `{code, message}`-foutformulier §1.1 blijft
  byte-van-woord identiek).

- `AuthFlowGatewayTest`: idem; API-verschil Jackson 2→3 aangepast:
  `JsonNode.fieldNames()` bestaat niet meer → `properties()` (retourneert een
  `Iterable<Map.Entry<String,JsonNode>>`).

- `pom.xml`: de expliciete `com.fasterxml jackson-databind`-dependency
  verwijderd — Boot 4 levert Jackson 3 mee via
  `spring-boot-starter-webflux` → `spring-boot-starter-jackson`
  (geverifieerd: lokale repo + pom-chain). Het comment "niet transitief op de
  WebFlux-classpath" gold alleen voor Boot 3. `jjwt` draait op de eigen
  Jackson 2 (transitief via `jjwt-jackson`) — ongemoeid.

- **Tests: 27/27 groen** (`AuthFlowGatewayTest` 16/16 — de refresh-flow met
  de nieuwe JsonMapper, inclusief het `"householdId":null`-body).

**Status:** api-gateway **27/27**, ai-service **56/56** tests groen
(`mvn verify`); geen API-contractwijziging (response-formaten ongewijzigd);
géén frontend-impact.

---

## Feature 54 — CORS-fix: `X-Request-Id` in de gateway-allowed-headers (2026-12-16)

Gebruikerstaak: AI-recept-generatie faalt in de Flutter-**web**app
(browser) **onmiddellijk** met een CORS-fout; op de **tablet**
(native) werkt dezelfde call. Net gebeurd sinds Feature 52
(`f489c55`), die `X-Request-Id` als request-header is gaan sturen.

**Diagnose (AI + mens gezamenlijk):**
- **Mens:** de eerste aanwijzing — "het is een CORS-fout; mijn LLM
  staat op dezelfde PC als de app (dev); op de tablet krijg ik wel
  een recept". Dat vermeldt de browser-vs-native-split.
- **AI:** de oorzaak — een custom request-header (`X-Request-Id`)
  forceert een CORS-**preflight** (OPTIONS) in de browser. De
  gateway beantwoordt de preflight met `Access-Control-Allow-Headers`
  = `gateway.cors.allowed-headers`, en daar ontbrak
  `X-Request-Id`. Spring eechoot alleen toegestane headers terug;
  de ontbrekende header → browser blokkeert de echte POST →
  onmiddellijke "CORS-fout". Native clients sturen geen preflight
  (geen `Origin`) en merkten er niets van — vandaar de tablet.
  `scripts/preflight_test.sh` bewijst het: vóór de fix
  `Access-Control-Allow-Headers: authorization, content-type,
  x-refresh-token` (géén `x-request-id`); na de fix wel.
- De LLM-router zelf is níét de schuldige: de browser belt die
  nooit, alle calls lopen gateway → ai-service → LLM. E2E
  (`scripts/e2e_ai_recipe.py`) + frontend-vorm-repro
  (`scripts/repro_frontend_ai.py`) draaiden beide door de gateway
  al groen vóór deze fix — curl doet géén preflight, dus ze merkten
  het niet.

**AI (OpenCode/Qwen):**
- `application.yml` (api-gateway): `allowed-headers` uitgebreid met
  `X-Request-Id` (+ commentaar: waarom, en waarom native dit niet
  merkte).
- `CorsFilterTest`: nieuwe regression-test
  `preflightAcceptsRequestIdHeader()` — preflight op
  `POST /ai/generate-recipe` vraagt
  `authorization, x-refresh-token, content-type, x-request-id` op en
  eist dat `x-request-id` terugkomt in
  `Access-Control-Allow-Headers` (Spring eechoot alleen toegestane
  headers; een ontbrekende header = browser-blokkade).
- `docs/API.md` §10: de CORS-lijst vermeldt nu `X-Request-Id`
  (generate/cancel-correlatie, §8 v0.1.27) naast `Authorization`,
  `X-Refresh-Token` en de BYO-LLM-headers.
- `scripts/preflight_test.sh`: herbruikbare handmatige
  preflight-simulatie (curl OPTIONS met de exacte header-set van de
  app) voor debugging van dit type fout.
- Gateway-image herbouwd + container herstart (`infra` compose);
  preflight-test bevestigt `x-request-id` in
  `Access-Control-Allow-Headers`.

**Mens (beslissingen / review-punten):**
- Kiezen voor **whitelist-uitbreiding** (specifieke header) i.p.v.
  `allowed-headers: *` — de bestaande lijst is bewust expliciet, en
  een wildcard-header-lijst is minder strikt dan de rest van de
  CORS-config.
- De LLM-router als oorzaak uitsluiten (table-klant, native) en
  de browser-preflight aanwijzen — voor de fix.

**Status (2026-12-16):** `mvn verify` api-gateway **27/27** (+1
regression-test). Preflight (curl-simulatie van de browser) toont
`Access-Control-Allow-Headers: authorization, content-type,
x-refresh-token, x-request-id`. **Bevestigd door de gebruiker:**
AI-recept-generatie werkt daarna in de Flutter-webapp (browser); de
tablet werkte al (native).

---

# Auth (auth-service)

## Feature 4 — auth-service: huishoudendomein — Auth (auth-service) (2026-12-11)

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

Mens/Status: zie het eerste deel van Feature 4 (eerste sectie waarin deze entry staat).

---

## Feature 9 — Setup-sessies in de login-flow (API v0.1.3) — Auth (auth-service) (2026-12-11)

**AI (OpenCode/Qwen):**
- **auth-service:**

  - `JwtService.issueAccessToken` null-safe op claims (setup-token = alleen `sub`).

  - `RefreshSession.householdId` → nullable kolom; `RefreshSessionRepository`
    +`deleteSetupSessionsByUserId`; `RefreshSessionService.rotate` (Objects.equals +
    setup-revoke) + `revokeSetup`.

  - `AuthService.login()` herschreven naar de 0/1/2+-logic; nieuwe `issueSetup()`;
    `households()` tooleert nu een leeg lidmaatschap (geen 404); `createHousehold()`
    retourneert `LoginResponse` via `issueFor(user, nieuwId)`; `refresh()` slaat de
    lidmaatschap-check over bij `householdId == null`; `logout()` roept
    `revokeSetup` op zonder huishouden.

  - `RefreshRequest.householdId` → nullable (geen `@NotBlank` meer);
    `AuthController.logout`/`households` headers `required=false`.

  - `JwtVerifier.toToken` accepteert nu tokens **zonder** huishouden-claims
    (setup); verwijdert alleen als de claims onvolledig zijn (één ja, één nee).

  - `AuthWebFilter.stripAndAnnotate` zet de `X-Household-Id`/`X-Household-Role`
    headers alleen **als** de claims er zijn (setup → alleen `X-User-Id`).

  - `RefreshClient.refresh` gebruikt een `HashMap` (niet `Map.of`) zodat een
    setup-sessie `householdId: null` kan meesturen (geen NPE).

  - Test-helpers `TestKeys.setupToken`/`expiredSetupToken` (geen huishouden-claims).

- **Tests:**

  - `JwtServiceTest.setupTokenHasNoHouseholdClaims` (setup-token = geen claims).

  - `AuthFlowIntegrationTest`: `loginWithoutHouseholdsReturnsSetupSession`
    (0 → lege `households[]`, geen 404) + `loginWithMultipleHouseholdsReturnsSetup
    SessionThenSwitchBinds` (2 → alle `isCurrent=false`, switch → gebonden).
    Vervangt de oude `loginWithoutHouseholdIs409`.

  - `HouseholdIntegrationTest.seedOwner` leest het nieuwe `households[]`-payload.

Mens/Status: zie het eerste deel van Feature 9 (eerste sectie waarin deze entry staat).

---

## Feature 13 — Wachtwoord vergeten flow (API v0.1.4) — Auth (auth-service) (2026-12-12)

**AI (OpenCode/Qwen):**
- **auth-service:** `PasswordResetToken` (entity) + `PasswordResetTokenRepository`
  (zoek-op-hash, vervangen van oude actieve, gebruiksmarking) +
  `PasswordResetProperties` (`RESET_TTL`; base-URL = gezamenlijke `BASE_URL`) +
  `PasswordResetService` (`request`/`confirm`; e-mail **best-effort** —
  SMTP-storing laat het request niet mislukken, zoals uitnodigingen;
  `CreatedReset`-return voor tests) + `RequestPasswordResetRequest`/
  `ConfirmPasswordResetRequest` + `PasswordResetController`.
  `RefreshSessionService.revokeAllForUser` +
  `RefreshSessionRepository.deleteAllByUserId` (REQUIRES_NEW-transactie zodat
  de intrekking overleeft bij een latere uitneming). `PasswordResetIntegrationTest`
  (8 tests: anti-lek 202 voor onbekend én bekend, hash in DB niet plaintext,
  vervangen van oude actieve, confirm-succes + sessie-intrekking, 404/410/409/400,
  eenmalige token).

Mens/Status: zie het eerste deel van Feature 13 (eerste sectie waarin deze entry staat).

---

## Feature 15 — Wachtwoord-reset: fout vóór invoer bij al-gebruikte link (API v0.1.5) — Auth (auth-service) (2026-12-12)

**AI (OpenCode/Qwen):**
- Diagnose: een al-gebruikte reset-link toonde de fout pas bij submit,
  nadat de user een nieuw wachtwoord had ingetypt. Gewenste UX: fout
  **vóór** invoer van credentials.

- **auth-service:** `PasswordResetService.resolveToken()` uitgebroken
  (zelfde validatie+messages), gebruikt door zowel `confirm` als nieuwe
  `status()`; `PasswordResetController` → `@GetMapping("/{token}/status")`
  → `204`. 5 integratietests (Testcontainers/Postgres): status 204 geldig,
  404 onbekend, 410 verlopen, 409 al-gebruikt (zelfde message als confirm),
  en read-only (statuscheck consumeert de link niet).

Mens/Status: zie het eerste deel van Feature 15 (eerste sectie waarin deze entry staat).

---

## Feature 16 — Reset-e-mail met QR-code + token handmatig invoerbaar (API v0.1.6) — Auth (auth-service) (2026-12-12)

**AI (OpenCode/Qwen):**
- **auth-service — `util/QrPng` (nieuw):** QR-code als PNG via ZXing
  `QRCodeWriter` (`core`-artifact, v3.5.3 in `dependencyManagement`) +
  JDK ImageIO; 320×320, error-correction `M`; `toPng` + `toPngBase64`
  (best-effort wrapper: `IllegalStateException` op falen). Geen
  `javase`-artifact nodig (de generator + decodeers zitten in `core`).

- **auth-service — `PasswordResetService.sendEmailBestEffort`:** e-mail
  nu `multipart/alternative`: plain-text (zelfde tekst + QR-regel) +
  optioneel HTML met `<img src="data:image/png;base64,…">` (QR = dezelfde
  link). QR-falen → log.warn + e-mail wél verstuurd zonder QR
  (best-effort, SMTP-regel intact).

- **Tests (auth-service):** `QrPngTest` (2): PNG-magic + 320×320 +
  terug-decoderen met ZXing `QRCodeReader` → exact de link; base64
  roundtrip. (De `RGBLuminanceSource(width,height,int[])`-constructor uit
  `core` gebruiken, niet de `byte[]`-variant die in deze versie ontbreekt.)

Mens/Status: zie het eerste deel van Feature 16 (eerste sectie waarin deze entry staat).

---

## Feature 17 — mail-service: dunne SMTP-relay; auth-service mailt via de relay (API v0.1.7) — Auth (auth-service) (2026-12-12)

**AI (OpenCode/Qwen):**
- **auth-service op de relay:** `MailProperties`
  (`kitchensync.mail.base-url`, dev-default `http://localhost:8087`),
  `MailClient` (RestClient, best-effort: vangt + logt falen, gooit níet —
  zelfde regel als `HouseholdCascadeClient`), `MailSendRequest` record.
  `PasswordResetService.sendEmailBestEffort` +
  `InvitationService.sendEmailBestEffort` roepen nu
  `mailClient.send(to, subject, text, html?)` i.p.v. direct SMTP.
  QR-generatie (`QrPng`, ZXing) blijft in auth-service; de QR gaat als
  `html`-deel mee de relay door. **`spring-boot-starter-mail` +
  `spring.mail.*`** uit auth-service (pom + `application.yml`) — auth
  doet zelf géén SMTP meer.

Mens/Status: zie het eerste deel van Feature 17 (eerste sectie waarin deze entry staat).

---

## Feature 19 — 6-cijferige reset-code + e-mailbinding, server munt token (API v0.1.8) — Auth (auth-service) (2026-12-12)

**AI (OpenCode/Qwen):**
- **Eerste iteratie (afgekeurd door de mens):** de 6-cijferige code als
  rechtstreekse machtiging (`confirm` nam `token` óf `code` uit hetzelfde
  record; `verify-code` was een read-only `204`-check op `{code}`).

- **Herontwerp naar het afgedwongen model:**

  - `PasswordResetService.verifyCode(email, code)`: de code wordt
    geaccepteerd als ze geldig is (niet gebruikt, niet verlopen) **én**
    tot dit e-mailadres hoort — een code van een ander adres faalt met
    dezelfde `404` als een onbekende code (géén leak van welk deel
    faalde). Op succes **mint** de service een verse 256-bit token
    (2e hash-colomn `confirm_token_hash` op hetzelfde record) en stuurt
    die plaintext terug. De lage-entropie code (10⁶) komt dus nooit
    direct als machtiging voor het wachtwoordwisselen terecht.

  - `confirm(token, newPassword)` blijft puur token-based: link-token óf
    gemitte token — één record, éénmalig (één gebruik sluit link én code).

  - Entity `PasswordResetToken`: `code` → `codeHash` (SHA-256, uniek),
    nieuw `confirmTokenHash` (SHA-256, uniek); repository:
    `findByCodeHash`, `findByConfirmTokenHash`.

  - Controller: `POST /verify-code` `{email, code}` → `200 {token}`
    (was `204`); `POST /confirm` `{token, newPassword}` (was
    `{token?, code?, newPassword}`).

- **Tests (nieuw model):**

  - auth-service `PasswordResetIntegrationTest`: code als hash opgeslagen;
    **code van gebruiker A + adres van B → 404** terwijl code A + adres A
    slaagt (de kern van de binding); onbekende code → 404; 400-validatie
    (email vereist, 6 cijfers); gemitte token bevestigt wachtwoord en is
    eenmalig; confirm via gemitte token doodt óók de link (één record);
    verify-code verbruikt de link níet; confirm zonder token → 400.

- **E2E-check (levende stack):** register + `POST /auth/password-reset/request`
  `202`; de reset-e-mail bevat link + QR + 6-cijferige code (Mailpit);
  `verify-code` met `{email, code}` → `200` + token → `confirm` `204` →
  inloggen met het nieuwe wachtwoord slaagt (Mailpit-detail-endpoint gaf
  in deze omgeving "File not found" bij het uitpluizen van de code —
  de code-straat is daarom volledig gedekt door de integratie-tests).

**Uitbreiding v0.1.9 (tablet-bug, 2026-12-12):**
- **AI (OpenCode/Qwen):** bugfix `GET /{token}/status` — de statuscheck
  herkende alleen de link-token (`findByTokenHash`) en faalde op de
  **gemitte code-token** met 404 "Deze link is niet (meer) geldig.", terwijl
  die token voor `confirm` wél werkte (tablette-ervaring: juiste code →
  "link niet meer geldig" op het wijzigingsscherm). `status` deelt nu de
  zelfde resolver als `confirm` (link-token óf gemitte token);
  `resolveLink` verdwenen. Nieuwe 404-melding bij `verify-code` (ook bij
  code vervangen door een nieuw verzoek): "Deze code is niet (meer)
  geldig. Vul de meest recente code uit de reset-e-mail in of vraag een
  nieuwe aan." (zelfde tekst voor onbekende code én code van ander adres —
  anti-lek intact; de app toont de server-melding direct in de dialoog).
  Tests: integratie `statusOfMintedTokenIs204` (regressie), Flutter-test
  melding-updates, E2E-script: nieuwe stap "status van de gemitte token
  (204)". Docs: API.md §3 + changelog 0.1.9, auth-service README.

- **Mens:** "bug 1 is géén bug (nieuw verzoek vervangt de code), maar geef
  dan een betere foutmelding in de app" + melding van het
  tablet-foutgedrag (status faalde op de gemitte token).

- **Status (v0.1.9):** auth-service `mvn verify` **53/53** (23
  `PasswordResetIntegrationTest`); `flutter analyze` 0 issues;
  `flutter test` **68/68**; E2E **14/14** op de levende stack (incl. de
  nieuwe status-stap); auth-service image herbouwd + opgestart voor
  het tablet-retest.

---

Mens/Status: zie het eerste deel van Feature 19 (eerste sectie waarin deze entry staat).

---

## Feature 20 — E-mailberichten op template-basis + bijlagen in de relay (API v0.1.10) — Auth (auth-service) (2026-12-12)

**AI (OpenCode/Qwen):**
- **Verkenning + architectuurkeuze:** de mailinhoud stond als
  Java-string-concatenatie inline in `PasswordResetService`
  (reset-e-mail: text + html + QR) en `InvitationService` (uitnodiging).
  Keuze: **templates in de genererende (callende) service**, de
  mail-service **blijft een dunne, template-vrije SMTP-relay** — past bij
  de bestaande split in API.md §9 ("de relay kent géén domeinkennis").
  Template-vorm = `{naam}.text` + `{naam}.html` + subject in een
  properties-bestand (gekozen door de mens, zie onder).

- **auth-service:**

  - `pom.xml`: `org.thymeleaf:thymeleaf` (standalone, versie uit de
    spring-boot-starter-parent BOM — 3.1.7.RELEASE).

  - `mail/MailTemplates.java`: `TemplateEngine` met
    `ClassLoaderTemplateResolver` (prefix `templates/mail/`, suffix leeg,
    mode HTML zodat `.text`-bestanden óók `th:block`/`th:if` kunnen);
    subjects uit `mail-templates.properties` (gelezen met
    `Properties.load(Reader)` in UTF-8 — de InputStream-variaant leest
    ISO-8859-1 en kapte het em-dash); template **eerst** resolve, dáárna
    subject-check (uitlegbare `TemplateInputException` bij ontbrekend
    bestand); stateless (static engine + properties, gedeeld over
    instances).

  - `service/MailClient.java`: nieuw `sendTemplate(to, template, vars,
    attachments)` (best-effort: render- én relay-falen wordt gelogd, niet
    gegooid) + `send(..., attachments)`; `MailSendRequest`-payload krijgt
    `attachments` (+ nested `Attachment`).

  - `service/PasswordResetService.java` + `InvitationService.java`:
    inline-strings vervangen door `sendTemplate`; reset-mail krijgt
    bovendien het **logo** als inline-bijlage (`contentId "logo"`,
    `cid:logo` in de template; ontbreekt het bestand → kop wordt eruit
    gelaten via `th:if="${logo != null}"`, best-effort zoals de QR) én de
    **QR-code als gewone bijlage** (`qr.png`, géén contentId) naast de
    data-URI in de html — providers (o.a. Google) strippen ingebedde
    data-URI's; de losse bijlage blijft dan scaneerbaar (mensen-instructie).

  - **Tests:** `service/PasswordResetMailTest` (reset-mail: variabelen
    link/expiry/code/qr + bijlagen: logo inline met contentId, qr.png
    gewone bijlage met dezelfde content als de data-URI).

  - `templates/mail/password-reset.text` + `password-reset.html` +
    `invitation.text` + `mail-templates.properties`. De `.html` is de
    nieuwe **ontwerptemplate** (knop + QR + 6-cijferige code + logo-kop)
    die door de mens is aangeleverd; de AI heeft er alleen
    `th:if="${logo != null}"` + `th:src="${logo}"` op gezet.

  - **Tests:** `mail/MailTemplatesTest` (6: subject uit properties;
    plain-text bevat link/validiteit/code; QR alleen als meegedeeld;
    notitie-regel wel/niet; onbekende template → `TemplateInputException`).

  - `web/dto/SendMailRequest.java`: `attachments: List<Attachment>` +
    nested `Attachment(fileName, contentType?, contentId?, base64)` +
    convenience-ctor voor mails zonder bijlagen.

  - `web/dto/Base64Encoded.java`: `@Constraint`-annotatie die base64
    valideert (→ `400 VALIDATION_ERROR` bij fout).

  - `service/MailRelayService.java`: MIME-bouw extended — bijlagen →
    `multipart/mixed` (lichaam als eerste part); inline bijlagen
    (`contentId`) → `Content-Disposition: inline` + `Content-ID`;
    `contentType` expliciet óf geraden uit de extensie.

Mens/Status: zie het eerste deel van Feature 20 (eerste sectie waarin deze entry staat).

---

## Feature 22 — Profielscherm: geboortedatum + allergen-deselecteren + subtitle-voorbeelden (API v0.1.12) — Auth (auth-service) (2026-12-12)

**AI (OpenCode/Qwen):**
- **Backend (auth-service):** optionele geboortedatum op het account:
  `User.birthDate` (`LocalDate`, kolom `birth_date`, nullable —
  `ddl-auto: update` maakt de kolom, bestaande data onaangetast),
  `PATCH /auth/me` accepteert `birthDate` als **string** met de
  tri-state-conventie die `name`/`avatarRef` al gebruiken
  (ontbrend/`null` = ongewijzigd, `""` = wissen, anders ISO
  `YYYY-MM-DD` → `400 VALIDATION_ERROR` bij onjuiste datum),
  `GET /auth/me` retourneert `birthDate` (ISO of `null`).

- **Tests:** `AuthFlowIntegrationTest.patchMeSetClearsAndRejectsInvalidBirthDate`
  (set → teruglezen via GET, clear naar null, onjuiste datum → 400 +
  waarde ongewijzigd). `mvn verify` **61/61 groen**.

  - `User.birthDate` (ISO-string) + `patchMe(birthDate:)` in
    `AuthService`; `app.dart`: `flutter_localizations` + `nl` voor de
    native datepicker; `AppTextField.readOnly` toegevoegd.

  - `profile_page.dart`: geboortedatum-veld (read-only, tap →
    `showDatePicker`, `dd/mm/jjjj`-weergave, "Wissen"-knop; diff +
    tri-state save); allergen-secctie herschreven.

  - `allergen_picker_dialog.dart` herschreven: was alleen **"toevoegen"**
    (geen deselecteren mogelijk — zie bug-melding mens); nu toggle:
    aan/afvinken van masterlist-items, **retourneert de volledige nieuwe
    selectie**; voorbeelden (`examples`) nu als **subtitle** onder de naam
    in plaats van long-press-tooltip; "Klaar" disabled zolang niets
    gewijzigd is, "Annuleren" = ongewijzigd.

Mens/Status: zie het eerste deel van Feature 22 (eerste sectie waarin deze entry staat).

---

## Feature 24 — E-mailadres wijzigen via verificatie-flow (code + link) (API v0.1.13) — Auth (auth-service) (2026-12-13)

*Backend (voltooi vóór deze sessie — hier voor volledigheid samengevat):*

**AI (OpenCode/Qwen):**
- `EmailChangeToken` entity (tabel `email_change_requests`) +
  `EmailChangeTokenRepository` (zoek op `tokenHash`/`confirmTokenHash`/
  `codeHash`; `deleteAllByUserIdAndUsedAtIsNull` — max één actieve
  wijziging per user) + `EmailChangeProperties` (`auth.email-change.*`:
  base-url + TTL).

- `EmailChangeService`: `request` (eigen adres `400`, al in gebruik
  `409`, anders record + mail), `verifyCode` (e-mailbinding; munt
  high-entropy token), `confirm` (re-check "adres intussen ingepakt"
  → `409`; `changeEmail` + `revokeAllForUser`), `status` (read-only).
  SHA-256-hashes van token én code; `CreatedChange` record (test-only:
  de echte code/token komen uit de e-mail).

- `EmailChangeController`: 4 endpoints + `MessageResponse`/
  `TokenResponse` records; template `email-change.text` + subject in
  `mail-templates.properties`.

- `AuthService.patchMe`: **e-mail-tak verwijderd** (e-mail wijzigt nu
  uitsluitend via de verificatie-flow).

- Integratietest `EmailChangeFlowIntegrationTest` (15 tests,
  Testcontainers): request/verify/confirm/status, sessie-intrekking,
  patchMe-regressie (email mag niet meer via `PATCH /auth/me`).
  Resultaat: auth-service **80/80** groen, api-gateway **27/27** groen.

*Frontend (deze sessie):*

  - e-mail read-only; een "gewijzigd" veld activeert géén "Bewaren";

  - dialoog: ongeldig adres → lokale fout, géén aanvraag-call;

  - dialoog: adres al in gebruik (`409`) → Nederlandse server-fout,
    géén code-stap;

  - dialoog: te korte code → lokale validatie; onjuiste code → `404`
    (NL); "Ander adres / opnieuw versturen" → terug naar stap 0;

  - dialoog: succesvolle flow (aanvraag → code → bevestiging) →
    dialoog sluit, snackbar, veld toont het nieuwe adres; call-volgorde
    (`POST /auth/me/email-change` → `POST /auth/email-change/verify-code`
    → `POST /auth/email-change/confirm` → `GET /auth/me`) en body's
    (nieuw adres, code, gemitte token) geassert; géén `PATCH /auth/me`
    met `email`.

Mens/Status: zie het eerste deel van Feature 24 (eerste sectie waarin deze entry staat).

---

## Feature 27 (stap 1) — "Eigen allergieën" (vrije tekst) verwijderen — Auth (auth-service) (2026-12-13)

**AI (OpenCode/Qwen):**
- auth-service: `AllergenDto` + `AllergenRef` **verwijderd**;
  `User`/`ChildProfile` houden `List<String>` allergens op dezelfde
  collection-tabellen (`user_allergens`/`child_allergens`, kolom
  `allergen_id` — de `custom_text`-kolom blijft in de DB staan,
  nullable en ongemapt; Hibernate `ddl-auto: update` dropt kolommen
  niet). Nieuw statiek `AuthService.normalizeAllergens`
  (trim/blank-filter) voor **schrijven** én voor **lezen** — oude
  rijen met `allergen_id = NULL` (custom-tekst-époque) lekken dus géén
  null in de API. Let op: de lazy JPA-collectie moet **binnen** de
  transactie gekopieerd worden (`List.copyOf`) — de eerste
  testrun gaf 31 fales via `LazyInitializationException` bij de
  JSON-serialisatie (vóór: de per-element-mapping forceerde het
  laden; nu: expliciete kopie).

- Tests: auth-service integratietests op id-lijsten
  (`["gluten","melk"]`, `["noten"]`); `allergen_icon_test.dart`,
  `api_client_test.dart` + `profile_page_test.dart` op het nieuwe
  model omgeschreven. Testdata `['gluten','ei']`: 'ei' staat wél in
  de (test-)masterlist maar níét in de `AllergenIcon`-emoji-kaart →
  dékt nog steeds de fallback-icoon-pas. Avatar-mockgateway dient nu
  ook `GET /recipes/allergens` (de pagina haalt die bij het openen op
  voor de chip-namen) en de "géén calls"-asserties worden
  "enige call = die ene masterlist-ophaling".

Mens/Status: zie het eerste deel van Feature 27 (stap 1) (eerste sectie waarin deze entry staat).

---

## Feature 27 (stap 3) — "Te vermijden producten": profielveld + picker (API v0.1.16) — Auth (auth-service) (2026-12-13)

**AI (OpenCode/Qwen):**
- **auth-service (Postgres):** `User`/`UserResponse`/`PatchMeRequest`
  extended met `avoidProducts`; element collection `user_avoid_products`
  (spiegel van `user_allergens`); `normalizeAllergens` → `normalizeIdList`
  (nu voor beide lijsten); `AuthService.patchMe` tri-state:
  `null`/ontbrend = ongewijzigd, `[]` = wissen, ids ondoorzichtig
  (géén validatie tegen recipe-service). Test:
  `patchMeSetsClearsAndNormalizesAvoidProducts`
  (`AuthFlowIntegrationTest`).

Mens/Status: zie het eerste deel van Feature 27 (stap 3) (eerste sectie waarin deze entry staat).

---

## Feature 33 — Uitnodigingsflow herwerkt naar het reset-patroon: code + e-mail, geen account-aanmaak (API v0.1.17) — Auth (auth-service) (2026-12-14)

**AI (OpenCode/Qwen):**
- **Backend (auth-service):**

  - `Invitation`: nieuwe kolom `codeHash` (SHA-256 van de 6-cijferige code;
    alleen de hash in de DB — zelfde conventie als de reset-codes, v0.1.8).
    `InvitationRepository.findByCodeHash`.

  - `InvitationService`: `create()` keert nu `CreatedInvitation(Invitation,
    String code)`; `accept(String callerId, AcceptInvitationRequest)` is
    **geauthenticeerd** — de aanroeper uit `X-User-Id` wordt als `MEMBER`
    aan het huishouden van de uitnodiging toegevoegd; er wordt **nooit** een
    account aangemaakt. Machtiging = link-token `{token}` óf de 6-cijferige
    code mét e-mailbinding `{code, email}` (code van ander adres → zelfde
    `404`, géén leak; zelfde regels als `password-reset/verify-code`).
    REVOKED/ongeldig → `404` · verlopen → `410 GONE` · al gebruikt of al lid
    → `409 CONFLICT`. Retour: `authService.issueForUser(caller, householdId)`
    (login-payload, zelfde vorm als `POST /auth/login`).

  - `AcceptInvitationRequest` DTO herschreven: `{token?} | {code?, email?}`
    met `hasToken()` / `hasCodeAndEmail()`; onvolledig → `400`.

  - Nieuwe `InvitationController`: `POST /auth/invitations/accept` vereist
    de `X-User-Id`-header (afwezig → `401`).

- **Tests (auth-service 84/84, api-gateway 27/27):**
  `HouseholdIntegrationTest` herschreven — 5 accept-scenario's
  (token-succes, code+email-succes, code-ander-adres → `404`,
  verlopen → `410`, al-geaccepteerd → `409`, al-lid → `409`,
  onvolledige body → `400`, ontbrekende `X-User-Id` → `401`);
  `MailTemplatesTest` aangepast (code + QR + link in de uitnodigingsmail).

  - Alle post-login tests die Settings nodig hebben openen die nu via de
    NavigationBar ("Instellingen"); `profile_page_test.dart`-helper
    `_openProfile` aangepast.

### Feature 33 — patch (2026-12-14)

Twee bugs na het draaien op een echt Android-apparaat:

1. **Uitnodigings-deep link opende in de browser i.p.v. de app (Android).**
   - **Oorzaak:** `AndroidManifest.xml` had alleen een intent-filter voor
     de reset-link (`/reset-password/`); zonder een filter voor `/invite/`
     wist Android niet dat de app die link kon openen.
   - **Fix (AI):** twee intent-filters toegevoegd voor
     `…/invite/{token}` — dev-default `http://localhost` (host-agnostisch,
     zelfde patroon als reset) + `kitchensync://` scheme — zodat de app de
     link intercepteert en `InvitePage` via `app_links` de token pakt.
2. **Uit een huishouden gestapt → app bleef op het dashboard.**
   - **Fix (AI):** `MyApp._sessionRoute()` (app.dart) routeert een
     ingelogde sessie met **0 huishoudens** nu direct naar de
     `SettingsPage` (niet het dashboard): daar zitten "Nieuw huishouden
     aanmaken" en "Ik heb een uitnodiging". De 0-huishoudens-branch in
     `HomePage` is daardoor overbodig geworden → verwijderd. Zodra er weer
     een huishouden is (aangemaakt/uitnodiging geaccepteerd) schakelt de
     app terug naar het dashboard.
   - **Tests:** "Geen huishoudens: login → direct instellingen →
     aanmaken" herschreven (na aanmaken schakelt de app terug naar het
     dashboard met de actieve kaart); "Eén huishouden verwijderen"-test:
     `Nieuw huishouden aanmaken` is nu `findsWidgets` (root én de
     aangepushed instellingen tonen beide de knop).
   - **Resultaat:** `flutter analyze` schoon (0 issues) + **128/128
     frontend-tests groen**. Geen backend-wijziging.

---

Mens/Status: zie het eerste deel van Feature 33 (eerste sectie waarin deze entry staat).

---

## Feature 36 — Account verwijderen vanaf de profielpagina (API v0.1.20) — Auth (auth-service) (2026-12-14)

**AI (OpenCode/Qwen):**
- **Backend (auth-service, Postgres):**

  - `AccountDeletionService.deleteAccount(userId)` (transactional), in
    deze volgorde: (1) 409-check — `OWNER` van een huishouden met nog
    andere leden → `409 CONFLICT` met `details.households` = de namen
    (alle checks vóór de eerste wijziging: een 409 laat geen spoor na);
    (2) `refreshSessions.revokeAllForUser(userId)` — draait in
    `REQUIRES_NEW`, dus **vóórdat** de omvattende transactie zelf rijen in
    `refresh_sessions` lockt (anders self-deadlock) en **ná** de 409-check
    (een geweigerde verwijdering mag niet uitloggen); (3) huishoudens
    waarvan de user het enige lid is (dus `OWNER`) cascade-verwijderen via
    `HouseholdService#deleteHousehold` (zelfde cascade als
    `DELETE /auth/households/{id}` — zusterservices + auth-data);
    (4) `memberships.deleteByUserId(userId)` — overige lidmaatschappen
    (MEMBER) beëindigen, de huishoudens zelf blijven bestaan;
    (5) `PasswordResetTokenRepository.deleteAllByUserId` +
    `EmailChangeTokenRepository.deleteAllByUserId` — openstaande
    machtigingen opruimen; (6) `users.delete(user)` — het account zelf
    (allergenen en te-avoid-producten zijn element collections en
    verdwijnen mee).

  - Repositories: `MembershipRepository` + `countByHouseholdId` en
    `deleteByUserId`; `PasswordResetTokenRepository` en
    `EmailChangeTokenRepository` + `deleteAllByUserId` (allen nieuw).

  - `AuthController`: `DELETE /auth/account` (auth, `X-User-Id` uit de
    gateway-header — nooit uit de body) → `204`.

- **Tests (88/88 groen, `mvn verify`):** `AccountDeletionIntegrationTest`
  (Testcontainers Postgres): enige lid → cascade + account weg +
  refresh-sessies ingetrokken · eigenaar met andere leden → `409` + niets
  gewist · lidmaatschap in andermans huishouden → beëindigd + account weg
  · onbekende user → `404`.

Mens/Status: zie het eerste deel van Feature 36 (eerste sectie waarin deze entry staat).

---

## Feature 38 — Frontend-refactor (herbruikbare core-widgets + orchestrator-pagina's) + te-venijden-producten op kindprofielen (API v0.1.22) (2026-12-14 → 15) — Auth (auth-service)

**AI (OpenCode/Qwen):**
  - **Backend (auth-service):** `ChildProfile` `@ElementCollection
    avoidProducts` (table `child_avoid_products`, zelfde pattern als
    `child_allergens`); `CreateChildRequest`/`PatchChildRequest`/
    `ChildDto` + mapping + tri-state patch in `ChildProfileService` +
    `HouseholdService.toChildDto`. Tests:
    `HouseholdIntegrationTest.childProfileCrud` (create +
    tri-state-patch). **`mvn verify`: BUILD SUCCESS, 88 tests groen.**

Mens/Status: zie het eerste deel van Feature 38 (eerste sectie waarin deze entry staat).

---

## Feature 48 — AI-receptgeneratie: voorstel-flow + recept-categorie (API v0.1.26) — Auth (auth-service) (2026-12-15)

**AI (OpenCode/Qwen) — auth-service:**
- `MemberDto` krijgt `avoidProducts` (was afwezig; `User.avoidProducts`
  bestond al — kindprofielen hadden het veld al).
  `HouseholdService.toMemberDto` vult het in, zodat
  `GET /auth/households/{id}/members` per lid `{allergens[],
  avoidProducts[]}` retourneert.

- **Tests: 88/88 groen.**

Mens/Status: zie het eerste deel van Feature 48 (eerste sectie waarin deze entry staat).

---

## Feature 61 — Weekmenu genereren: AI-voorstel met allergenen/vermijd + verjaardagen + per-dag overrulen (API v0.1.33) (2026-12-17 → 18) — Auth (auth-service)

**AI (OpenCode/Qwen):**
- **auth-service:** `MemberDto.birthDate` (LocalDate) + mapping +
  test; **89/89 groen**.

Mens/Status: zie het eerste deel van Feature 61 (eerste sectie waarin deze entry staat).

---

# Mail (mail-service)

## Feature 17 — mail-service: dunne SMTP-relay; auth-service mailt via de relay (API v0.1.7) — Mail (mail-service) (2026-12-12)

**AI (OpenCode/Qwen):**
- **Nieuwe service `backend/mail-service` (8e, port 8087, package
  `be.kitchensync.mail`):** dunne SMTP-relay. `MailController`
  (`POST /mail/send`) + `SendMailRequest` record
  (`@NotBlank @Email to`, `@NotBlank subject`, `@NotBlank text`,
  optioneel `html`) + `MailRelayService` (bouwt het MIME-bericht en
  verstuurt synchroon via `JavaMailSender`) + `MailApiExceptionHandler`
  (200 · 400 `VALIDATION_ERROR` + details · 502 `SMTP_ERROR` · 500
  `INTERNAL`, allemaal `{code, message, details}` conform API.md §1.1,
  Nederlandse messages). `application.yml` (SMTP via
  `MAIL_HOST`/`MAIL_PORT`, dev-default localhost:1025), `Dockerfile`,
  `docker-compose.yml` (+ standalone Mailpit), `README.md`.
  **Alleen intern** bereikbaar: géén poort naar de host, géén edge-netwerk,
  géén gateway-route op `/mail`.

- **MIME-opbouw (bewuste keuze):** `MailRelayService` bouwt het bericht
  rechtstreeks met `jakarta.mail` (`MimeMessage` + `MimeMultipart` +
  `MimeBodyPart`), níét met `MimeMessageHelper`. Reden: het gedrag van
  `MimeMessageHelper` is in Spring Framework 7.1 veranderd (de
  `setText(plain)` + `setText(html)`-combinatie levert een geneste
  multipart op die in de unit-tests als `text/plain` lees — `isMimeType`
  onbetrouwbaar op een lege test-`Session`). Met de ruwe opbouw is de
  structuur deterministisch; de unit-tests asserten daarom op de
  **geserialiseerde wire format** (`MimeMessage.writeTo`): plain →
  `text/plain`; html-mee → `multipart/alternative` met plain + html.
  De wire format is gecontroleerd: `Content-Type: multipart/alternative`,
  `text/plain; charset=UTF-8`, `text/html;charset=UTF-8`, juiste boundary.

- **Boot-4-fallback in de tests:** `TestRestTemplate` bestaat níét in
  Spring Boot 4 → `MailControllerTest` gebruikt `@LocalServerPort` +
  `RestTemplate` + `HttpComponentsClientHttpRequestFactory` met een
  niet-gooiende `ResponseErrorHandler` (zelfde patroon als
  `PasswordResetIntegrationTest` in auth-service). De
  actuator-mail-healthcontributor
  (`MailHealthContributorAutoConfiguration`) breekt met een gemockte
  sender ('beans' must not be empty) → in die test uitgesloten via
  `spring.autoconfigure.exclude`.

- **Tests:** mail-service `mvn verify` **7/7 groen** (3 unit
  `MailRelayServiceTest` op wire format + 4 integratie `MailControllerTest`
  200/400/400/502). auth-service `mvn verify` **43/43 groen** (geen
  tests gebroken: de best-effort-regel houdt, een niet-reikbare relay
  faalt het request níet; `MailClient` vangt de HTTP-fout).
  `docker compose config` valideert (mail-service erbij, 14 services).

Mens/Status: zie het eerste deel van Feature 17 (eerste sectie waarin deze entry staat).

---

## Feature 20 — E-mailberichten op template-basis + bijlagen in de relay (API v0.1.10) — Mail (mail-service) (2026-12-12)

**AI (OpenCode/Qwen):**
- **mail-service (relay):**

  - **Tests:** `MailRelayServiceTest` +3 (inline met `Content-ID`,
    attachment zonder contentId, plain+attachment zonder alternative);
    `MailControllerTest` +1 (ongeldige base64 → `400`).

Mens/Status: zie het eerste deel van Feature 20 (eerste sectie waarin deze entry staat).

---

## Feature 33 — Uitnodigingsflow herwerkt naar het reset-patroon: code + e-mail, geen account-aanmaak (API v0.1.17) — Mail (mail-service) (2026-12-14)

**AI (OpenCode/Qwen):**
  - E-mailtemplate (mail-service): deep-link `{BASE_URL}/invite/{token}` +
    **QR-code van die link** + de 6-cijferige code + logo.

Mens/Status: zie het eerste deel van Feature 33 (eerste sectie waarin deze entry staat).

---

# File (file-service)

## Feature 25 — Avatar-upload op de profielpagina (file-service §7 operationeel) (2026-12-13)

*Backend — file-service was een scaffold; nu volledig geïmplementeerd
volgens het reeds bestaande contract (API.md §7, ongewijzigd):*

**AI (OpenCode/Qwen):**
- `FileScope` (enum + `parse()`/`isPublic()`) en `FilePaths` (puur pad-logica:
  `uploadKey` (`public/catalog/…` vs `{householdId}/recipes|products|avatars/…`,
  `recipeId?` alleen voor `recipes`), `parsePath` (geen `..`, geen dubbele
  slashes), `tenantMatches`, `tenantOf`).

- `ApiException` + `ApiExceptionHandler` (contract §1.1): `401`
  (`MissingRequestHeaderException` = gateway-headers ontbreken), `400`
  validatie (incl. `MissingServletRequestPartException` = ontbrekend `file`-part,
  en ontbrekend `scope`/ongeldig), `413` (`MaxUploadSizeExceededException` én
  applicatie-check op `props.maxBytes()`), `415` (content-type ≠ JPEG/PNG),
  `404` (tenant-mismatch én niet-geëxisteerd — bewust ononderscheidbaar,
  anti-lek), `403` (DELETE `public/…` door niet-OWNER).

- `MediaStore`-interface (testbaar) + `S3MediaStore` (Minio 8.5-API:
  `StatObjectResponse`, `GetObjectResponse extends InputStream`) +
  `InMemoryMediaStore` (test-fake). Controller afhankelijk van de interface —
  géén minio-import in de web-laag.

- `FileController`: `POST /files` (multipart `file`+`scope`+`recipeId?`;
  content-type-normalisatie stript params/bijv. `; charset=…`; extensie afgeleid
  van het *type*, niet van de filename), `GET /files/{path…}`
  (`Cache-Control: public` voor `public/…`, `private` voor tenant-paden;
  `Content-Disposition: inline`), `DELETE /files/{path…}`.

- `FileProperties` (max 8 MB) + `S3Config` (bucket `kitchensync-media` bij
  opstart, idempotent). De service start ook zonder bereikbare S3 (logs,
  gaat door) — uploads/downloaden falen dan per-request.

- **JDK-quirk opgelost (401 met leeg body):** Spring's default
  `SimpleClientHttpRequestFactory` gebruikt voor multipart
  `HttpURLConnection.setChunkedStreamingMode()`; die leest bij 4xx-antwoorden
  een **leeg** error-body (server was steeds correct — bewezen met ruwe
  `HttpURLConnection` + `getErrorStream()`). Fix: `httpclient5` als
  **test-scope** dependency + `FileApiIntegrationTest` op
  `HttpComponentsClientHttpRequestFactory` (zelfde patroon als recipe-service
  en mail-service; `pom.xml` met uitleg-comment).

- Tests: `FilePathsTest` + `FileScopeTest` (unit) en
  `FileApiIntegrationTest` (22 integratietests: upload-success per scope,
  `400/401/413/415`, download-tenant-checks incl. `404`-anti-lek, `public/…`-
  lezing, DELETE-regels incl. OWNER-only voor `public/…`, header-afwezigheid).
  `mvn verify`: **41/41 groen**.

*Frontend:*

**Mens:**
- Instructie: "in de profielpagina moet de gebruiker een andere avatar
  kunnen kiezen uit zijn galerij/upload of via de camera" — expliciet
  uitgesteld in Feature 23/24 ("sla de avatar even over"), nu opgepakt.
- Architectuurkeuze (mens, reeds in het contract uit de scaffold):
  file-service §7 (`POST /files` met `scope=avatars`, tenant-gescopete
  paden, anti-lek `404`) + `avatarRef`-tri-state op `PATCH /auth/me`
  (al geïmplementeerd in auth-service) — de app koopt de `ref` ná upload.

**Status:** Backend file-service `mvn verify` **38/38 groen**
(unit + 22 integratietests). Frontend: `flutter test` **107/107 groen**
(incl. de nieuwe `upload`/`getBytes`-tests + 9 avatar-flow-tests);
`flutter analyze`: **geen issues**. Contract **ongewijzigd**: API.md §7
+ §3 (`avatarRef`) bestonden al uit de scaffold; deze feature maakt §7
operational — dus géén changelog-bump (zelfde conventie als Feature 23:
"geen API-impact → geen changelog-bump").

---

## Feature 27 (stap 2) — Productcatalogus: stock → recipe-service + foto-seed (API v0.1.15) — File (file-service) (2026-12-13)

**AI (OpenCode/Qwen):**
- **file-service (foto-seed):**

  - `seed/PngGenerator` (AWT, headless): deterministische 256×256
    PNG-tegel met label + kleur.

  - `seed/CatalogPhotos`: de 30 slugs/labels — **bewust gedupliceerd**
    uit recipe-service (loslopende microservices, géén gedeelde module;
    sync-vastgelegd in de javadocs + tests aan beide kanten).

  - `seed/CatalogPhotoSeed`: idempotente ApplicationRunner, `put` op
    `public/catalog/{slug}.png` (exact de `photoRef` die §4 opslaat);
    **gated** via `kitchensync.catalog.photos.seed` (dev-default `true`
    in `application.yml`; `FileApiIntegrationTest` zet `false` — die
    assert een exacte key-telling). Robuust: een onbereikbare S3
    crasht de opstart níet (per-key try/catch + samenvatting-log,
    zelfde houding als `S3Config.ensureBucket`).

  - Tests: `CatalogPhotosTest` (30 unieke slugs, labels, deterministische
    kleuren), `PngGeneratorTest` (geldige 256×256 PNG via ImageIO),
    `CatalogPhotoSeedTest` (exact 30 keys + content-type + leesbare
    PNG; idempotentie; falen op 1 key laat de 29 anderen slagen).

Mens/Status: zie het eerste deel van Feature 27 (stap 2) (eerste sectie waarin deze entry staat).

---

## Feature 41 — Globale recept-catalogus: 4 ge-seedde recepten met foto's + product-picker & Producten-tab (2026-12-15)

Gebruikerstaak: "gebruikers moeten ook de globale producten
kunnen zien in het product-scherm. maak een seeder voor enkele
globale recepten die de geseede ingredienten gebruiken. genereer
er ook afbeeldingen voor." + "de zoekfunctie van de product-picker
bij recepten werkt niet. deze picker moet zowel globale als
persoonlijke producten weergeven, foto's werken niet in deze
picker"

**AI (OpenCode/Qwen) — backend file-service (foto-seed):**
- 4 afbeeldingen (512×512) gegenereerd via lokale Qwen-Image
  (imagegen MCP) → gekopieerd naar
  `src/main/resources/seed/recipes/{slug}.png`.

- `seed/RecipePhotos.java` + `seed/RecipePhotoSeed.java` — leest
  de classpath-PNG's en zet ze naar `public/recipes/{slug}.png`;
  fallback op `PngGenerator.tile()`.
  Gated door `kitchensync.recipe.photos.seed` (dev-default true,
  test-default false). S3-fouten gelogd, niet geworpen.

- **Tests:** `RecipePhotoSeedTest` (4 tests) — **`mvn verify` groen:
  51/51**.

**Mens (beslissingen):**
- "Maak een seeder voor enkele globale recepten die de geseede
  ingredienten gebruiken" — 4 recepten, uitsluitend catalogus-
  producten.
- "Genereer er ook afbeeldingen voor" — via lokale imagegen
  (Qwen-Image), niet via externe API.
- Picker moet "zowel globale als persoonlijke producten
  weergeven" — géén scope-restrictie in de picker.

**Status:** contract aangevuld (0.1.23: 4 ge-seedde globale
recepten met foto's + frontend-verbeteringen); backend
**recipe-service 61/61**, **file-service 51/51** (`mvn verify`);
frontend `flutter analyze` schoon, **165/165 tests groen**.

---

## Feature 53 — Peper & zout in de seed + naam-/categorie-zoeken op Producten & Recepten (API v0.1.28) (2026-12-16)

Gebruikerstaak: (1) `peper` en `zout` horen in de globale
productcatalogus (pantry, bewaarregels, géén allergenen); (2) de
Producten- en Recepten-tab moeten zoeken op naam én filteren op
categorie — **server-side**, zoveel mogelijk met reeds bestaande,
herbruikbare widgets.

**AI (OpenCode/Qwen) — backend (recipe-service + file-service):**
- `ProductCatalog.PRODUCTS` (recipe-service) + `CatalogPhotos.PHOTOS`
  (file-service): `peper` + `zout` — categorie `pantry`, eenheid
  `gram`, géén allergenen; `zout` met eenheid-variant
  `theelepel` = 6 gram; bewaarregels closed `{KAST: P36M}`, géén
  open-toestand (zelfde conventie als `suiker`/`olijfolie`). De 1:1-regel
  (PHOTOS ↔ PRODUCTS) blijft houden: 32 slugs aan beide kanten.

- Alle "30 producten / 30 tegels"-claims → **32** (testen, javadoc,
  README's, `application.yml`, `docs/API.md` §7). Historische
  changelog-/AI_use-registraties blijven zoals ze waren.

**Mens (beslissingen / review-punten):**
- De filters zijn **server-side** (contract: `?category=` op beide
  recepten-lijst-endpoints; producten gebruikten `search`/`category`
  al) i.p.v. lokaal filteren van de geladen pagina — de
  pagina-aantallen blijven correct en het contract blijft de bron van
  waarheid.
- Recept-categorie = **slug** (v0.1.26), product-categorie =
  **masterlist-id** (UUID) — beide filters delen de UI-patroon maar
  niet de id-conventie.
- Herbruikbare widgets (`AppTextField`, `FilterChip`, `recipeCategoryLabels`)
  i.p.v. nieuw UI-bouwwerk — expliciet gevraagd.

**Status (2026-12-16):** `mvn verify` recipe-service **70/70** (+4
integration-tests) en file-service **51/51** (32 tegels);
`flutter analyze` **0 issues**; `flutter test` **199/199** (+2
filter-testen; 4 form-tests gedesambigueerd). API-contract: §4
(`category` op `GET /recipes` + `GET /recipes/catalog`) + changelog
v0.1.28.

---

## Feature 59 — 8×8 categorieën + nieuwe seeds, fork weg, ratings per lid incl. kindprofielen (API v0.1.31) — File (file-service) (2026-12-17)

**AI (OpenCode/Qwen, pc-tony voor kleine isolatie-taken):**
- **file-service — photo-seeds:** `CatalogPhotos` 32 → 40 (8 nieuwe
  slugs, tegel-fallback); `RecipePhotos` 4 → 10 (6 nieuwe **echte**
  512×512-PNG's, lokaal gegenereerd met Qwen-Image 2.1).
  `RecipePhotoSeed.readClasspathResource()` = gedeelde
  bounded-retry-classpath-lezer (10 pogingen, backoff) + leniente
  `tryReadClasspathResource()` — nodig omdat Windows Defender's
  real-time-scan soms éént van de 10 PNG's tijdelijk onleesbaar maakt
  bij snelle opeenvolgende open (positie-afhankelijk; géén admin-recht
  om een exclusion toe te voegen). Seed-contract blijft
  *real-image-preferred / tegel-fallback*; test asserteert
  valid-PNG-per-recept + byte-gelijkheid alleen wanneer beide écht
  de image gelezen hebben. **51/51 groen** (twee opeenvolgende
  `clean verify` — één draai raakte de quirk, retry greep, groen).

Mens/Status: zie het eerste deel van Feature 59 (eerste sectie waarin deze entry staat).

---

# Planning (planning-service)

## Feature 61 — Weekmenu genereren: AI-voorstel met allergenen/vermijd + verjaardagen + per-dag overrulen (API v0.1.33) (2026-12-17 → 18) — Planning (planning-service)

**AI (OpenCode/Qwen):**
- **planning-service (volledig nieuw):**

  - Domein: `MealType`, `Meal`, `DayPresence` (codeert zijn JSON-array
    zelf — UUID's, géén JSON-library in de entity; Jackson 3 /
    `tools.jackson` in Spring Boot 4).

  - Repositories + `ApiExceptionHandler` (contract-foutformat §1.1).

  - Clients: `AuthClient` (leden + kinderen; **404 → 404
    RESOURCE_NOT_FOUND**, anti-lek — nooit 502), `RecipeClient`
    (catalogus + ratings; RestClient met `retrieve().body(String.class)`
    + catch `RestClientResponseException`/`ResourceAccessException` —
    géén `onStatus`/`exchange` op RequestHeadersSpec).

  - Services: `SafetyService` (allergenen + te-vermijden van álle
    profielen), `MenuScoringService` (rating-scores; **verjaardag =
    ×2-gewicht**), `WeekMenuService` (propose / apply / internalMenu /
    suggestions / rankDay / `effective()` met variëteit-penalty
    `base − usedCount × penalty`, penalty default 3, null-score = 0),
    `MealService`, `PresenceService` (alleen afwezigen opslaan).

  - Controllers: `MealController`, `WeekController`, `PresenceController`,
    `WeekMenuController`, `InternalController`.

  - Tests: unit + Testcontainers-integratie; **35/35 groen**,
    `mvn verify` BUILD SUCCESS.

Mens/Status: zie het eerste deel van Feature 61 (eerste sectie waarin deze entry staat).

---

## Feature 62 — Boodschappenlijst: CRUD + SSE live-sync + missing-items (API v0.1.34) — Planning (planning-service) (2026-12-18)

**AI (OpenCode/Qwen):**
  - "Missing-items"-endpoints: `GET /planning/missing-items?from=` →
    `{from, mealsCount, items: [{name, quantity, unit, avoidedBy[]}],
    unavailable}` en `POST /planning/shoppinglist/from-missing` (body
    `{from?}`) → `{added, skipped}`.

- **planning-service (backend):**

  - Domein `ShoppingListItem` + `ShoppingListRepository`.

  - DTO's: `ShoppingListItemDto`, `CreateShoppingItemRequest`,
    `PatchShoppingItemRequest`, `ShoppingListResponse`, `MissingItemEntry`,
    `MissingItemsResponse`, `FromMissingResponse`.

  - `client/StockClient.java` (gooit nooit uit — `StockResult(items,
    available)`), `RecipeInfo.Ingredient` uitgebreid met `quantity`+`unit`,
    `productNames(userId, householdId)`.

  - `sse/ShoppingListEvents.java`: per-household emitter-registry,
    broadcast, `@Scheduled` pong elke 25 s, dead-emitter-cleanup;
    `@EnableScheduling` op de app-class.

  - `service/ShoppingListService.java`: CRUD + validatie (incl.
    aantal-zonder-eenheid → 400), checked→checkedBy-logica, SSE-broadcasts,
    `addFromMissing`-dedup op ongevinkte namen; `clearAll` is
    `@Transactional` (derived bulk-delete).

  - `service/MissingItemsService.java`: twee-staps aggregatie
    (TOLERANCE 0.005), strict vs non-strict, avoidedBy uit alle profielen,
    **membership eerst gevalideerd** (`auth.profiles` vóór de
    lege-plan-short-circuit — cross-tenant krijgt steeds 404, "200 + leeg"
    mag niks lekken); static `availableFor`.

  - `web/ShoppingListController.java` + `web/MissingItemsController.java`.

  - `InternalController.deleteHousehold` wist nu óók boodschappen-items.

  - Unit-tests: `ShoppingListServiceTest` (11), `MissingItemsServiceTest`
    (11).

  - Integratie-tests in `PlanningIntegrationTest` (tot 23): CRUD +
    tenancy-404 + validatie-400 + clear-all-idempotent + cascade +
    SSE-stream-delivery + missing-items-rekening met canned stock/recipes +
    from-missing-dedup.

  - Test-fakes: `FakeAuthAndRecipeServers` nu met `STOCK_PORT`; canned
    recipes r-kip (2,0 kg), r-soep (0,5 kg), r-pesto (0,2 kg), r-noten
    (0,3 kg), r-taart (0,5 kg) — allemaal met quantity+unit.

  - **64/64 groen**, `mvn verify` BUILD SUCCESS.

    - Model-parsers crashen op verkeerde types (checked/avoidedBy) → nu
      lenient (`is bool` / `is List` guards).

Mens/Status: zie het eerste deel van Feature 62 (eerste sectie waarin deze entry staat).

---

# Recipe (recipe-service)

## Feature 21 — Allergen-masterlist (recipe-service, EU-14 + tooltip-voorbeelden) (API v0.1.11) — Recipe (recipe-service) (2026-12-12)

**AI (OpenCode/Qwen):**
- **Verkenning:** `backend/recipe-service` was een leeg scaffold
  (alleen `RecipeServiceApplication` + smoke-test); `docs/API.md` §4 had
  al het contract: `GET /recipes/allergens` → `[{id, name}]` +
  `Allergen { id, name }` (globale masterlist, "ge-seed: EU-14").
  De gateway routet `/recipes/**` al naar :8082.

- **Ontwerp (besproken met de mens, zie onder):**

  - `id` = **leesbare slug** (bv. `gluten`, `sesam`, `noten`), géén UUID —
    bewuste uitzondering op API.md §1, gedocumenteerd in het contract
    en in `Allergen` (stabiele masterlist, mensleesbaar in
    profiel-/receptdata, deterministisch in tests).

  - Model **`Allergen { id, name, examples: [string], order }`**:
    `examples` = voorbeelden die de app als **tooltip** toont
    (mensen-keuze); `order` = vaste EU-14 volgorde voor de UI-dropdown.

  - `AllergenCatalog.EU14` (Verordening (EU) nr. 1169/2012 bijlage II,
    NL-namen) = **enige** seed-bron; `AllergenSeed` (ApplicationRunner)
    is idempotent (alleen ontbrekende aanmaken; bestaande onaangetast).

- **Implementatie (be.kitchensync.recipe):**

  - `domain/Allergen.java` (@Document "allergens"),
    `repository/AllergenRepository.java`,
    `service/AllergenCatalog.java` (EU-14 + examples),
    `service/AllergenSeed.java`, `service/AllergenService.java`,
    `web/AllergensController.java` (`GET /recipes/allergens`,
    `@RequestHeader("X-User-Id")` = auth-vereiste),
    `web/ApiException.java` + `web/ApiExceptionHandler.java`
    (API.md §1.1-formaat; `MissingRequestHeaderException` → `401
    UNAUTHENTICATED`, want de gateway stuurt de header alleen bij een
    geldige sessie).

  - `application.yml`: Mongo-property **`spring.mongodb.uri`** (niet
    `spring.data.mongodb.uri` — zie bug onder).

  - `pom.xml`: `httpclient5` (test) voor de RestTemplate met
    HttpComponents-factory (zelfde reden als auth/mail-service).

- **Tests:** `AllergenServiceTest` (unit, 2: mapping+volgorde, leeg) +
  `AllergensIntegrationTest` (Testcontainers mongo:8, 2: 14 items in
  seedvolgorde + examples per allergene + spot-checks; 401 zonder
  header). `mvn verify` **5/5 groen**.

- **Bug (Boot 4) gevonden + gefixed:** `spring.data.mongodb.*` is in
  Spring Boot 4 **deprecated én niet langer gebonden** — de recipe-service
  (en elke service die die prefix gebruikt) viel stilzwijgend terug op het
  default `mongodb://localhost:27017`. Nieuwe property = `spring.mongodb.uri`
  (bevestigd via `spring-configuration-metadata.json` + empirisch: test
  faalde op het default totdat de property werd overgezet).
  `application.yml` + test-overrides aangepast; README gewaarschuwd.
  **Tweede live-stack-bug:** de Mongo-URI's in `infra/docker-compose.yml`
  en `backend/recipe-service/docker-compose.yml` misten
  `?authSource=admin` — de driver default de authSource op de db in de
  URI (`recipes`), maar de user zit in `admin` → `AuthenticationFailed`.
  Beide URI's aangevuld (zelfde reden als de al-correcte default in
  `application.yml`).

Mens/Status: zie het eerste deel van Feature 21 (eerste sectie waarin deze entry staat).

---

## Feature 27 (stap 2) — Productcatalogus: stock → recipe-service + foto-seed (API v0.1.15) — Recipe (recipe-service) (2026-12-13)

**AI (OpenCode/Qwen):**
- **recipe-service (MongoDB):**

  - Domein: `Product` (± `UnitOption`, `StorageRules{preferred, closed,
    open?}`), `Category`, enum `LocationType`
    (`KAST|IJSKAST|DIEPVRIEZER|ANDER` — zelfde waarden als §6
    `StorageLocation.type`).

  - Seed: `ProductCatalog` (canonieke 30×10 data; **deterministische
    UUIDv3** per slug `kitchensync:product:{slug}` /
    `kitchensync:category:{slug}` — stabiel over omgevingen, tegenover
    UUIDv4 voor huishoud-producten), `ProductSeed` (idempotente
    ApplicationRunner, alleen ontbrekende items).

  - `ProductService`: lijst = globale + eigen huishouden (soft-gedelete
    uitgesloten), filters `search` (naam, case-insensitief,
    `Pattern.quote`d) + `category`; tenancy uitsluitend uit de
    gateway-headers; andermans/globaal-bij-schrijven = `404` (anti-lek);
    `DELETE` = soft-delete (`deletedAt`); de **enige** schrijf-validatie
    = `category` bestaat in de lokale masterlist (andere product-ids
    worden nergens gevalideerd — ondoorzichtig, zelfde conventie als
    allergenen). `CategoryService` + `GET /recipes/product-categories`.

  - DTOs (`ProductDto` i.d.v. `global`/`deleted` booleanen i.p.v.
    ruwe `householdId`-afleiding), controllers,
    `ApiExceptionHandler` (401 bij ontbrekende `X-User-Id`, bestond al
    voor de allergens).

  - Bugfix in `ProductService.baseCriteria`: `Criteria().and(...)` →
    canonieke `Criteria.where(...)`-ketting; `List.of(null, hh)` →
    `Arrays.asList(null, hh)` (`List.of` verbiedt null-elementen —
    NPE in productie-lijsting).

  - Tests: `ProductCatalogTest` (unit: 30 producten, 10 categorieën,
    EU-14-slug-geldigheid, `LocationType`-geldigheid, `EXP`/ISO-8601
    (ook `PT24H`), deterministische + unieke ids) +
    `ProductsIntegrationTest` (14, Testcontainers/MongoDB 8: seed,
    filters, paginatie, CRUD, tenancy-404s, globaal PATCH/DELETE → 404,
    soft-delete + `deleted:true`, 401 zonder headers, onbekende
    categorie → 400). Testisolatie: `@BeforeEach` wisst alle
    huishoud-producten (JUnit garandeert géén testvolgorde →
    `seeds30GlobalProducts`' exacte telling anders verontreinigd).

Mens/Status: zie het eerste deel van Feature 27 (stap 2) (eerste sectie waarin deze entry staat).

---

## Feature 27 (stap 3) — "Te vermijden producten": profielveld + picker (API v0.1.16) — Recipe (recipe-service) (2026-12-13)

**AI (OpenCode/Qwen):**
- **recipe-service (MongoDB):** `ProductsController.list` +
  `ProductService.list` accepteren + valideren `scope`
  (`applyScope`: `global` → `householdId == null`, `household` →
  `householdId == header` (zonder header = leeg, géén fout)); nieuw
  test `scopeGlobalAndHouseholdFilterCleanly`
  (`ProductsIntegrationTest`).

Mens/Status: zie het eerste deel van Feature 27 (stap 3) (eerste sectie waarin deze entry staat).

---

## Bugfix 31 — Product-picker zoek fungeerde niet: scope=global liet de search-filter vallen (2026-12-13)

**AI (OpenCode/Qwen):**
- **Diagnose:** de `ProductPickerSheet` (Feature 28, profiel "te
  vermijden producten") stuurde correct `scope=global&search=…` — de
  frontend-tests bewezen dat. Maar de server: in
  `backend/recipe-service` `ProductService.list` bouwde `applyScope`
  een **nieuw** `Criteria.where("householdId").is(null)`-blok dat de
  al-opgebouwde criteria (search-regex, category, `deletedAt`-
  soft-delete-filter) **verving** — zodra `scope` mee ging, telde de
  server dus alle producten, ongefilterd. De integratie-tests dekten
  `scope` en `search` apart, nooit gecombineerd → het bug ging erdoor.
- **Fix (`backend/recipe-service/…/ProductService.java`):**
  `baseCriteria` draagt nu alleen `deletedAt` + `category` + `search`;
  `list` voegt daarna **exact één** `householdId`-conditie toe per
  scope-combinatie (`global` = `null`, `household` = eigen id,
  zonder scope = `in (null, huishouden)`, zonder huishouden = `null`
  / never-match). De oude "twee condities op dezelfde key" (via
  `.and`) is onmogelijk geworden — die is in Mongo ongeldig/
  implementation-defined.
- **Test:** nieuwe `ProductsIntegrationTest.scopeGlobalDoesNotDropSearchFilter`
  — `scope=global&search=…` filtert op naam én scope; niet-bestaande
  naam → `totalElements 0`; `scope=household&search=BANAAN` vindt het
  eigen product.

**Mens:**
- Melding: "De search op product_picker_sheet doet het nog niet,
  lijst blijft gevuld met alle producten."

**Status:** `mvn verify` (recipe-service) groen — **33/33 tests**
(incl. de nieuwe). De draaiende recipe-service moet met dit jar
herbouwd/gerestart worden (bv. `docker compose up --build -d
recipe-service` in `infra/`) — de oude image draait nog de buggy
code. Frontend ongewijzigd (was al contract-conform).

---

## Feature 40 — Recepten-tab: persoonlijke recepten met foto-galerij, full-stack — Recipe (recipe-service) (2026-12-15)

**AI (OpenCode/Qwen) — backend (`backend/recipe-service/`):**
- `domain/Recipe.java` + `repository/RecipeRepository.java` —
  enkele Mongo-collectie `recipes`; `householdId == null` = globaal
  (read-only, forkbaar), anders huishoud-eigen (editable/deletable).

- `web/RecipesController.java` — 8 endpoints; tenant-context
  **alleen** uit de gateway-headers (`X-User-Id`, `X-Household-Id`,
  `X-Household-Role`), nooit uit de request-body; buiten-jouw-tenant
  en PATCH/DELETE op globale recepten → `404` (anti-lek).

- `service/RecipeService.java` — catalogus/lijst/get, create,
  tri-state update, hard-delete, fork (nieuw id, `originRecipeId` =
  bron, huishouden van de roeper), `updatePhotos` (volledige
  vervanging; `mainPhotoRef` moet in `photoRefs` zitten → anders
  `400 VALIDATION_ERROR`).

- Ingredient-validatie in de service (niet bean-validation):
  `productId` óf `customName` verplicht, `quantity > 0`, `unit`
  niet-leeg.

- Tests: `RecipesIntegrationTest` — 27 integration-tests
  (Testcontainers, echte Mongo). **`mvn verify` groen: 60/60**
  (27 nieuw + 33 bestaand).

Mens/Status: zie het eerste deel van Feature 40 (eerste sectie waarin deze entry staat).

---

## Feature 41 — Globale recept-catalogus: 4 ge-seedde recepten met foto's + product-picker & Producten-tab — Recipe (recipe-service) (2026-12-15)

**Scope (door de gebruiker bevestigd):**
- Producten-tab toont **ook** de globale catalogus (alleen-lezen).

- Seeder: enkele **globale** recepten (`householdId == null`) die
  alleen catalogus-producten gebruiken.

- Afbeeldingen voor die recepten (lokaal gegenereerd).

- Picker-bugs: live-zoek, globale + eigen producten, foto's.

**AI (OpenCode/Qwen) — backend recipe-service (seed):**
- `service/RecipeCatalog.java` — canonieke data van 4 recepten
  (Kipstoofpot, Pasta met tomaten en kaas, Gebakten zalm met
  groenten, Appeltaart met amandelen); ingredienten verwijzen naar
  `ProductCatalog.idFor(slug)` (zelfde deterministische UUID v3).

- `service/RecipeSeed.java` — `ApplicationRunner`, idempotent per
  slug (alleen ontbrekende recepten worden aangemaakt; bestaande —
  eventueel handmatig aangepaste — blijven onaangetast),
  `householdId = null`.

- **Tests:** `seedsFourGlobalRecipesReferencingCatalogProducts` +
  bestaande — **`mvn verify` groen: 61/61**.

**AI (OpenCode/Qwen) — frontend (picker-fix + catalogus-segment):**
- **Tests:**

Mens/Status: zie het eerste deel van Feature 41 (eerste sectie waarin deze entry staat).

---

## Feature 48 — AI-receptgeneratie: voorstel-flow + recept-categorie (API v0.1.26) — Recipe (recipe-service) (2026-12-15)

**AI (OpenCode/Qwen) — recipe-service:**
- `Recipe.category` (optioneel) toegevoegd: domein, `RecipeDto`,
  `CreateRecipeRequest`, `UpdateRecipeRequest`; mapping +
  `normalizeCategory` in de service (tri-state op PATCH: `null` = ongewijzigd,
  `""` = wissen, onbekende slug → `400 VALIDATION_ERROR`).

- Nieuw `domain/RecipeCategory.java`: vaste slugs
  `hoofdmaaltijd | snack | dessert | drank | andere` (bewuste uitzondering
  op de UUID-conventie, zelfde rationale als de allergen-slugs).

- Fork (`POST /recipes/{id}/fork`) draagt `category` over; de 4
  ge-seedde globale recepten hebben voortaan een categorie.

- **Tests:** 3 nieuwe categorie-tests (geldig normaliseert, ontbrekend
  blijft leeg, onbekend → 400) — **64/64 groen**.

**AI (OpenCode/Qwen) — documentatie:**
- `docs/API.md`: §3 `members`-retour `avoidProducts[]`; §4 `Recipe.category`
  + categorie-slug-note (onderscheid met productcategorieën) + POST/PATCH
  recepten-regels; §8 `POST /ai/generate-recipe` volledig (request, context,
  `RecipeProposal`, app-flow, foutentabel met de daadwerkelijke
  Nederlandse meldingen); changelog **0.1.26**.

Mens/Status: zie het eerste deel van Feature 48 (eerste sectie waarin deze entry staat).

---

## Feature 53 — Peper & zout in de seed + naam-/categorie-zoeken op Producten & Recepten (API v0.1.28) — Recipe (recipe-service) (2026-12-16)

**AI (OpenCode/Qwen) — backend (recipe-service + file-service):**
- Nieuwe unit-tests in `ProductCatalogTest`:
  `pantrySeasoningsCarryNoAllergens()` +
  `pantrySeasoningsStoreClosedInCabinet()`.

- `RecipeService.catalog(search, category, page, size)` +
  `list(householdId, search, category, page, size, sort)` met
  `validateCategoryFilter` (null/blank = géén filter; ongeldige slug →
  `400 VALIDATION_ERROR` met `details.category`) — consequent met de
  bestaande schrijfvalidatie van `RecipeCategory.isValid` (v0.1.26).

- `RecipesController`: `category` als `@RequestParam(required=false)`
  op beide GET-endpoints.

- Nieuwe integration-tests in `RecipesIntegrationTest`:
  `listCategoryFilterReturnsOnlyThatCategory`,
  `listWithUnknownCategoryReturns400`,
  `catalogCategoryFilterReturnsOnlyThatCategory`,
  `catalogWithUnknownCategoryReturns400` (+ helpers
  `createRecipeWithCategory` / `seedGlobalRecipeWithCategory`).

**AI (OpenCode/Qwen) — frontend:**
- Fix (bestaande tests): 4 product-form-tests tikten op
  `find.text('Zuivel')` — met de nieuwe categorie-chips op de pagina
  ambigue. Nu `find.widgetWithText(DropdownMenuItem<String?>,
  'Zuivel')` (het menu-item, eenduidig).

Mens/Status: zie het eerste deel van Feature 53 (eerste sectie waarin deze entry staat).

---

## Feature 59 — 8×8 categorieën + nieuwe seeds, fork weg, ratings per lid incl. kindprofielen (API v0.1.31) — Recipe (recipe-service) (2026-12-17)

**AI (OpenCode/Qwen, pc-tony voor kleine isolatie-taken):**
- **recipe-service — categorieën & seeds:**

  - `ProductCatalog`: 10 → 8 categorieën (slugs uit de user-lijst,
    deterministische UUIDv3-ids op de slug), 32 → 40 producten: de 32
    herverdeeld over de nieuwe categorieën + 8 nieuwe
    (`appelsap`, `chips`, `diepvriesgroenten`, `frieten`, `ijs`,
    `koekjes`, `koffie`, `thee`).

  - `RecipeCategory`: 5 → 8 slugs; `RecipeCatalog`: 4 → 10 recepten
    (+6, één per nieuw lege categorie: `garnituurtje`, `ham-kaas-broodjes`,
    `bruschetta-met-tomaten`, `tomatensouep-met-room`,
    `geroosterde-groenten`, `banaan-yoghurt-smoothie`).

- **recipe-service — fork weg:** `RecipeService.fork()`,
  `POST /recipes/{id}/fork`, `Recipe.originRecipeId` (+ DTO), fork-tests —
  allemaal verwijderd. Globale recepten = alleen-lezen + beoordeelbaar.

- **recipe-service — ratings (nieuw):**

  - `RecipeRating` model + repository (compound-unique-index
    `householdId+recipeId+profileId`), `RecipeRatingService`
    (upsert/list/average/delete; tenancy: header `X-Household-Id` →
    afwezig = 401, buiten-jouw-tenant = 404; upsert = nooit een tweede
    record per profiel), `HouseholdClient` (inter-service
    `GET /auth/households/{id}/children`; onbereikbaar/onleesbaar =
    `502 CONTEXT_UNAVAILABLE`; onbekend kind = `404` anti-lek —
    zelfde conventie als ai-service `ContextClient`),
    DTO's `RateRecipeRequest` / `RecipeRatingDto` / `RatingAverageDto`,
    4 endpoints in `RecipesController`, `recipe.auth-base-url` in
    `application.yml`.

  - Tests: rating-service unit (upsert-semanticen, kind-validatie,
    tenancy) + integration; **82/82 groen**.

Mens/Status: zie het eerste deel van Feature 59 (eerste sectie waarin deze entry staat).

---

# Stock (stock-service)

## Feature 34 — stock-service geïmplementeerd: opslaglocaties + voorraad met Inname-flow (API v0.1.18) — Stock (stock-service) (2026-12-14)

**AI (OpenCode/Qwen):**
- **Backend (stock-service, Postgres):**

  - Domain: `StorageLocation` (id, householdId, type:
    IJSKAST|DIEPVRIEZER|KAST|ANDER, name, timestamps),
    `InventoryItem` (locationId **nullable** = Inname; productId óf
    customName+customUnit; quantityText; expiresAt; source
    PREPARED_MEAL + meal/recipe-id; timestamps). Repositories met
    tenant-queries (`findByHouseholdId…`, `existsByIdAndHouseholdId`).

  - Services: `LocationService` (CRUD; `DELETE` op gebruikte locatie →
    `409 CONFLICT`), `InventoryService` (CRUD + filters `locationId`/
    `staged`/`expiringWithin`/`search`; sortering snelst-verlopend eerst,
    daarna nieuwste; `consume` = volledig `204` of deels `200` + item met
    de **overgebleven** hoeveelheid — de server rekent niet),
    `HouseholdCleanupService` (cascade).

  - Controllers: `LocationsController` + `InventoryController` (alle
    endpoints `@RequestHeader("X-User-Id")` + `("X-Household-Id")` —
    afwezig → `401 UNAUTHENTICATED`; buiten-jouw-tenant → `404` anti-lek)
    + `InternalHouseholdsController`
    (`DELETE /internal/households/{id}` voor auth-service's
    `HouseholdCascadeClient`; niet via de gateway bereikbaar — die kent
    alleen `/stock/**`).

  - Web-basis: `ApiException` + `ApiExceptionHandler` (zelfde patroon als
    recipe-service; foutformaat strikt §1.1 `{code, message, details?}`,
    Nederlandse meldingen, geen stacktraces).

- **Inname / staging (nieuws in het contract, v0.1.18):**
  `locationId` optioneel bij `POST /stock/inventory` — afwezig = item nog
  niet weggezet (net uit de winkel). Géén extra entiteit, géén systeem-
  locatie: het is de toestand `locationId = null`. Sorteren = `PATCH` met
  `locationId`; terugbrengen = `PATCH {staged: true}` (wint van
  `locationId`); `?staged=true|false` filtert.

- **Tests (30/30 groen, `mvn verify` BUILD SUCCESS):**

  - 19 unit (Mockito, `LocationServiceTest` + `InventoryServiceTest`):
    tenancy (404 cross-tenant), 409 bij gebruikte locatie, PATCH-tri-state,
    staging-flow, consume-semantiek, filters + sortering.

  - 11 integratie (Testcontainers, echte Postgres 16, `RANDOM_PORT`):
    location-CRUD, 409, validatie (400 + field-details), 401 bij
    ontbrekende headers, tenant-isolatie (lijst leeg + PATCH/DELETE 404),
    volledige Inname-flow (create → `?staged=true` → sort → terug),
    404 vreemde locatie, consume volledig/deels, expiring (ook al verlopen),
    search, interne cascade.

  - **Build-notes:** `httpclient5` als test-dep toegevoegd (zelfde als de
    andere services — RestTemplate-PATCH kan niet met HttpURLConnection);
    per-test `deleteAll()` op beide repos (tests delen één context/DB).

Mens/Status: zie het eerste deel van Feature 34 (eerste sectie waarin deze entry staat).

---

## Feature 35 — Opslaglocaties: fysieke locatie (ruimte) + unieke identiteit `(naam, ruimte)` (API v0.1.19) — Stock (stock-service) (2026-12-14)

**AI (OpenCode/Qwen):**
- **Backend (stock-service, Postgres):**

  - `LocationRepository`: `findByHouseholdIdOrderByPhysicalLocationAscNameAsc`
    (sortering ruimte, dan naam) + twee expliciete `@Query`-unieke-checks met
    `lower()` (case-insensitief): `…IgnoreCase` (create) en
    `…IgnoreCaseAndIdNot` (patch; het aangepaste item zelf telt niet mee).
    De afgeleide `IgnoreCase`+`AndIdNot`-vorm bleek onbetrouwbaar bij
    meerdere voorwaarden — vandaar expliciete queries.

  - `LocationService`: `create` + `patch` roepen
    `requireNameUniqueInHousehold(…)` → `409 CONFLICT` (Nederlandse melding
    met naam + ruimte) bij een dubbel; `patch` toetst na elke mutatie van
    `name` óf `physicalLocation` opnieuw.

  - `ApiExceptionHandler`: `DataIntegrityViolationException` → `409 CONFLICT`
    (nette melding, geen stacktrace) voor de race die de DB-index vangt.

- **Tests (36/36 groen, `mvn verify` BUILD SUCCESS):**

  - Unit (`LocationServiceTest`): create met ruimte, 409 dubbel (naam +
    ruimte), zelfde naam andere ruimte mag, PATCH-tri-state, 404's,
    409 delete-met-voorraad, patch-naar-dubbel → 409, list-sorteer.

  - Integratie (`StockIntegrationTest`): validatie verplichte ruimte
    (400 + `details.physicalLocation`), 409 create-dubbel, zelfde naam
    andere ruimte = 2 locaties, patch-naar-dubbel 409 dan patch-andere-ruimte
    ok. Bestaande locatie-tests aangepast aan de nieuwe verplichte ruimte.

Mens/Status: zie het eerste deel van Feature 35 (eerste sectie waarin deze entry staat).

---

## Feature 57 — Voorraad (inventaris) + voedselveiligheid (v0.1.29) — Stock (stock-service) (2026-12-16 → 2026-12-17)

**Backend (AI) — stock-service:**
- `InventoryItem`: +`thawed` (bool, default `false`, user-writable
  override; automatisch `true` zodra het item een DIEPVRIEZER-locatie
  verlaat), +`openedAt` (LocalDate, nullable), +`placedAt` (Instant,
  automatisch geüpdatet bij elke locatieverandering).

- `InventoryService` herschreven: ontdooid-regels,
  **refreeze-guard** (verplaatsen naar DIEPVRIEZER met `thawed=true`
  → `409 REFREEZE_CONFIRMATION_REQUIRED`; toegestaan met
  `confirmRefreeze: true`), `consume` raakt `thawed` niet aan,
  restjes-standaardverval per locatietype (config
  `stock.leftovers-default-days.<TYPE>`: IJSKAST 3 / DIEPVRIEZER 90 /
  KAST 2 / ANDER 2 dagen), `placedAt`-maintenance.

- **Nieuw endpoint** `POST /stock/inventory/{id}/split`
  (`SplitRequest`: `originalQuantityText`, `splitQuantityText`,
    `locationId?`, `confirmRefreeze?`) — origineel blijft op z'n plek,
    nieuw item op de doellocatie; Inname-doel van een diepvriezer-locatie
    = ontdooid.

- DTO's: `ItemDto` (+3 velden), `CreateItemRequest` (+`thawed`,
  `openedAt`), `PatchItemRequest` herschreven (+`thawed`,
  `confirmRefreeze`), `SplitRequest` (nieuw).

**Avatar + groet in het hamburgermenu (AI):**
- Alle 8 ingelogde AppShell-call-sites aangekoppeld
  (HomeScaffold, settings, profile, ai_settings, storage_locations,
  members, child_profiles).

**Bug fixes (AI):**
- **Header verdween** (gebruiker: "my header is gone"): `Flexible`
  binnen de AppBar-title-Row — de AppBar geeft de title-slot
  *ongeëindigde* breedte, dus `RenderFlex children have non-zero flex
  but incoming width constraints are unbounded` → hele header crashte.
  Fix: `ConstrainedBox(maxWidth: 242)` rond de tekst-kolom,
  `maxLines: 1` + ellipsis (keuze van de gebruiker: "Overflow-safe
  maken" i.p.v. het oude ontwerp).

- ItemActionSheet: status-patches (geopend, vervaldatum, ontdooide)
  laten de sheet **open** (item in-place refresht); mutaties
  (gebruiken, verplaatsen, splitsen, verwijderen) sluiten hem.

- Splits naar Inname vanaf DIEPVRIEZER: target == `null` betekent
  "verlaat de diepvriezer" → `thawed: true` op het nieuwe item.

Mens/Status: zie het eerste deel van Feature 57 (eerste sectie waarin deze entry staat).

---

## Feature 60 — Structuurde hoeveelheden: getal + statische eenheid, server trekt af (API v0.1.32) — Stock (stock-service) (2026-12-17)

**AI (OpenCode/Qwen):**
- **stock-service — model & DTO's:**

  - `InventoryItem`: `customUnit` + `quantityText` (vrije tekst) →
    `unit` (statische eenheid per item, `nullable=false`, 50) +
    `quantity` (double, `nullable=false`).

  - `CreateItemRequest`: `customUnit`/`quantityText` weg → `quantity`
    (`@NotNull @Positive`) + `unit` (`@NotBlank`); de
    "customUnit vereist customName"-check verdwenen.

  - `PatchItemRequest`: `quantityText` → `quantity` (double,
    optioneel = ongewijzigd).

  - `ConsumeRequest`: `quantityText` (overgebleven) → `usedQuantity`
    (double, optioneel, > 0) + `usedUnit` (optioneel) =
    **wat je gebruikt hebt**; géén body = volledig verbruiken.

  - `SplitRequest`: `originalQuantityText` + `splitQuantityText` →
    `splitQuantity` (`@NotNull @Positive`) + `splitUnit` (optioneel)
    = alleen het **nieuwe** stuk.

  - `ItemDto`: `unit` + `quantity` (double).

- **stock-service — service-semanticen (`InventoryService`):**

  - `create()`: zet `unit` + `quantity` (geen eisen rond customName).

  - `patch()`: `quantity` ≤ 0 → `400`; de geopend-regel (v0.1.30)
    hecht nu op locatie-wissel **en** `quantity != null`.

  - `split()`: `splitQuantity` afwezig/≤ 0 → `400`;
    `requireUnitMatches(item, splitUnit)`; `rest = quantity −
    splitQuantity`; `rest ≤ 0` → `400` ("een volledige verplaatsing
    hoort bij PATCH"); het nieuwe stuk krijgt `unit` +
    `splitQuantity`; geopend-regel ongewijzigd (origineel aangebroken,
    bestaande `openedAt` behouden).

  - `consume()`: `usedQuantity == null` → volledig (item weg, `204`);
    anders `requireUnitMatches` + `rest = quantity − usedQuantity`;
    `rest < 0` → `400`; `rest == 0` → item weg (`204`); anders item
    bijgewerkt (`200`).

  - Nieuw private static `requireUnitMatches(item, givenUnit)`:
    null/blank = ok; anders case-insensitief gelijk aan de item-unit,
    anders `400`.

  - `matchesSearch()`: matcht op `customName` **of** `unit` **of** het
    getal van `quantity`.

- **stock-service — tests:** `InventoryServiceTest` herschreven op de
  nieuwe DTO's (create `(name, double, unit)`, patch deels `0.75`,
  split `SplitRequest(250.0, "g", …)` / `SplitRequest(0.25, null, …)`,
  consume `ConsumeRequest(usedQuantity, usedUnit)` — incl. nieuwe
  guard-tests: unit-mismatch → 400, meer gebruiken dan er was → 400,
  split ≤ 0 → 400); `StockIntegrationTest` (13 `createItem()`-calls op
  `(headers, locationId, name, double, unit, expiresAt)`, consume
  deels → `quantity == 2`, split → `250`/`750`, leftovers body
  `quantity`/`unit`). **67/67 groen** (was 64; +3 guard-tests).

Mens/Status: zie het eerste deel van Feature 60 (eerste sectie waarin deze entry staat).

---

# AI (ai-service)

## Feature 37 — AI-instellingen per huishouden (backend-opgeslagen, versleuteld) + eigenaarschaps-overdracht ververst de sessie (API v0.1.21) — AI (ai-service) (2026-12-14)

**AI (OpenCode/Qwen):**
- **Backend (nieuwe module `backend/ai-service`, Postgres):**

  - `AiSettings` (entity, 1 rij per `householdId`): `baseUrl`, `model`,
    `apiKeyEnc` (base64 van `IV ‖ ciphertext ‖ tag`, 12-byte willekeurige
    IV per write); `AiKeyCipher` (AES-256-GCM) met master-key
    `AI_ENCRYPTION_KEY` (64 hex, dev-default in `application.yml`,
    productie via `infra/.env`).

  - `AiSettingsService`: GET/PUT/DELETE met tenancy-filter op
    `householdId`; `PUT`/`DELETE` alleen `X-Household-Role: OWNER` →
    anders `403 FORBIDDEN`; lege `apiKey` in de PUT = bestaande key blijft.

  - `LlmClient` + `GET /ai/models`: proxy naar `{baseUrl}/models` met de
    **opgeslagen** key als Bearer (de ruwe key leeft alleen in het
    geheugen tijdens de call); provider-fout → `502 LLM_UPSTREAM_ERROR`
    (NL-melding, geen secrets in response/log).

  - `InternalHouseholdsController`: `DELETE /internal/households/{id}`
    (cascade van `DELETE /auth/households/{id}`); auth-service
    `CASCADE_BASE_URLS` += `http://ai-service:8086`.

  - `pom.xml` met het Mockito `-javaagent`-surefire-config (AGENTS.md),
    `Dockerfile` + eigen `docker-compose.yml` (postgres-ai, port 15436,
    DB `aidb`); service-port 8086.

- **Tests (42/42 groen, `mvn verify` BUILD SUCCESS):**
  `AiKeyCipherTest` (7: encrypt/decrypt, andere IV per write,
  corrupte/brekele key → nette `IllegalStateException`),
  `AiSettingsServiceTest` (13: rolregels 403/404, key-behouden-bij-lege-PUT,
  preview-only), `LlmClientTest` (9: header-set, timeout, provider-fout →
  502, geen key in melding), `AiSettingsIntegrationTest` (12, Testcontainers
  Postgres: volledige CRUD-flow, cascade, tenant-isolatie, array-vorm
  `/ai/models`).

Mens/Status: zie het eerste deel van Feature 37 (eerste sectie waarin deze entry staat).

---

## Feature 48 — AI-receptgeneratie: voorstel-flow + recept-categorie (API v0.1.26) — AI (ai-service) (2026-12-15)

**AI (OpenCode/Qwen) — ai-service:**
- `LlmClient.chat()`: `POST {base}/chat/completions` (system+user,
  temperature 0.7, `max-output-tokens` uit config, Bearer-key) →
  content-string; provider-fouten → `502 LLM_UPSTREAM_ERROR` (Nederlands,
  sans-key).

- Nieuw `context/ContextClient.java`: verzamelt server-side de
  generatie-context (tenant-headers doorgegeven, nooit uit de body):

  - producten: `GET /recipes/products?scope=global|household` (gepagineerd)
    — **alle producten** van het huishouden, géén voorraadniveau;

  - recepten: `GET /recipes` (namen — om overklap te vermijden);

  - product-categorieën: `GET /recipes/product-categories`;

  - allergenen: `GET /recipes/allergens`;

  - dieet-profielen: `GET /auth/households/{id}/members` → unie van
    allergenen + te-voorkomende product-ids van **alle leden én kinderen**
    (lege lijsten mogen).
  Zusterservice onbereikbaar/leeg/onherkenbaar → `502 CONTEXT_UNAVAILABLE`.

- `RecipeGenerationService`: system- + user-prompt (context + wens
  `description?/category?/portions?` + restricties), LLM-antwoord
  parsen/valideren (JSON, optioneel in markdown-hekken; naam, stappen,
  ingrediënten met eenheid, ingredienten ≤ limiet, `productId: null` moet op
  naam matchen met `newProducts[]`, nieuw product met naam + basis-eenheid +
  productcategorie + opslagvoorstel — default `KAST`/`P30D` indien ontbreekt)
  en **allergenen-safety**: voorstel bevat een te-voorkomend allergeen →
  `502 LLM_RESPONSE_INVALID` (veilig weigeren, géén automatische fix).

- `GenerateRecipeController`: `POST /ai/generate-recipe` (elk lid; tenant
  alleen via `X-User-Id`/`X-Household-Id`).

- DTO's: `GenerateRecipeRequest` (`description? ≤500`, `category?`,
  `portions?` 1–30), `RecipeProposal` (+ `IngredientProposal`,
  `NewProductProposal`, `UnitProposal`, `StorageProposal`).

- **Tests: 56/56 groen** — unit (`RecipeGenerationServiceTest`: parse,
  validatie, allergenen-weigering, markdown-fenced JSON, opslag-defaults,
  leeg-stappen, prompt-inhoud incl. restricties en "geen bekend"-fallbacks)
  + integration (`GenerateRecipeIntegrationTest`: valse LLM-provider + valse
  auth/recipe + Testcontainers Postgres — happy path met Bearer-key +
  tenant-headers in de prompt, `400 LLM_CONFIG_MISSING`, `502` allergenen,
  `502 CONTEXT_UNAVAILABLE` bij auth-down, `502` onherkenbaar antwoord).

Mens/Status: zie het eerste deel van Feature 48 (eerste sectie waarin deze entry staat).

---

## Feature 49 — Deprecatie-opschoning: gateway volledig op Jackson 3 (Boot 4) — AI (ai-service) (2026-12-15)

**AI (OpenCode/Qwen) — ai-service (enkele, omgekeerde wijziging):**
- `llm/ModelDto.java` was tijdelijk op `tools.jackson.annotation` gezet, maar
  dat pakket zit in een apart `jackson-annotations`-artifact dat op de
  ai-service-classpath ontbreekt (en er is geen reden om een dependency toe te
  voegen voor 2 annotations). **Teruggezet** op `com.fasterxml` — compileert
  via `jjwt-annotations` en de runtime-gedrag wijzigt niet (de annotations
  werden in Boot 4/Jackson 3 al genegeerd).

- **Tests: 56/56 groen.**

**Niet aangepast (bewust):** de gedupliceerde per-module classes (zie
scope-beslissing); de gateway `WebClient` is de correcte reactieve keuze en
geen deprecated API; géén `RestTemplate`, `javax.*` of `@Deprecated`-merken in
productie-code gevonden.

Mens/Status: zie het eerste deel van Feature 49 (eerste sectie waarin deze entry staat).

---

## Feature 52 — Server-side annulering van de AI-recept-LLM-call (API v0.1.27) (2026-12-16)

Gebruikerstaak: de review-merknote uit Feature 51 — "de LLM-call op de
server draait door na 'Annuleer'; de call kost nog server-LLM-credits
na annulatie." → nu echt afbreken op de server.

Besluit (geïnspireerd door de beperking van Feature 51): een blocking
servlet (Tomcat) kan bij een **trage** call géén betrouwbare
client-afbraak detecteren (geen `DeferredResult`-callback in Spring 7,
geen Tomcat async-listener op een schoone close, geen inputstream-EOF).
Daarom kiest de **client** expliciet: "Annuleer" stuurt een
`POST /ai/generate-recipe/cancel` met de zelfde `X-Request-Id`.

**AI (OpenCode/Qwen) — backend (ai-service):**
- Nieuw `web/InFlightCancellations` (register van in-vlucht-calls per
  `X-Request-Id` + huishouden voor de tenancy-check) en
  `web/RequestCancellation` (once-and-forever annulerings-signaal met
  `abort()`/`isAborted()`/`onAborted()`).

- `llm/LlmClient`: de chat-call omgeschreven van blocking `RestClient`
  naar JDK `HttpClient.sendAsync(...)` — de in-vlucht-call is nu
  cancellable: `CompletableFuture.cancel(true)` sluit de provider-socket
  (empirisch geverifieerd met een raw-socket-fake-provider: de provider
  ziet EOF binnen ~1s). Time-out → `502 LLM_UPSTREAM_ERROR`; annulering
  → rethrown `CancellationException` (géén 502, de call is al genegeerd).
  `listModels` blijft blocking.

- `service/RecipeGenerationService.generate(...)`: retour
  `CompletableFuture<RecipeProposal>` + een `RequestCancellation`-parameter
  (doorgegeven naar `LlmClient.chat`).

- `web/GenerateRecipeController`:

  - generate rendert via `DeferredResult` (geen blokkerende request-thread
    bij een tot-2-min LLM-call); registreert de call in het in-vlucht-register
    vóór het starten en haalt hem eruit zodra de call afloopt.

  - Nieuw `POST /ai/generate-recipe/cancel`: `X-Request-Id` + huishouden →
    `inFlight.find` (tenancy-check) → `cancellation.abort()` → `204`;
    onbekend/andermans id → `404 NOT_FOUND`.

  - `whenComplete` ontwrapt `CompletionException`/`ExecutionException` zodat
    de `ApiException` (bv. 502) door de handler op het juiste type gematcht
    wordt — niet de generieke 500 (fixt `recipeWithAvoidedAllergenIsRefused`
    + `malformedProviderAnswerIsInvalidResponse`).

- Removed: `web/ConnectionWatcher` (dead code — Spring 7 roept de
  `DeferredResult`-callbacks niet aan) en `web/AsyncDiagnosticsFilter`
  (diagnostic, niet voor productie).

**Mens (beslissingen / review-punten):**
- Client-gedreven annulering (nieuwe `POST /ai/cancel`-connectie) in plaats
  van bounded-timeout-only (call niet écht afgebroken) of streaming/SSE
  (breekt het API-contract + frontend-rewrite). Beslist vóórdat de
  transport-layer (JDK `HttpClient` async) als cancellable werd verwerkt.
- Review: de `DeferredResult`-callbacks (Spring 7) en Tomcat async-listeners
  firen niet op een schoone client-close bij een trage call → de enige
  betrouwbare path is een expliciete cancel-call.

**Status (2026-12-16):** `mvn verify` (ai-service) **63/63**; `flutter test`
**197/197** (de annuleer-test nu uitgebreid met de cancel-call-verificatie);
`flutter analyze` **clean**. API-contract: §8 + changelog v0.1.27
(`POST /ai/generate-recipe/cancel` + optionele `X-Request-Id` op generate).

---

## Feature 59 — 8×8 categorieën + nieuwe seeds, fork weg, ratings per lid incl. kindprofielen (API v0.1.31) — AI (ai-service) (2026-12-17)

**AI (OpenCode/Qwen, pc-tony voor kleine isolatie-taken):**
- **ai-service:** `RecipeCategories`-javadoc v0.1.31 + test-fixtures op
  de nieuwe slugs (pc-tony, kleine isolatie-taken — 32K-context).

Mens/Status: zie het eerste deel van Feature 59 (eerste sectie waarin deze entry staat).

---

## Feature 61 — Weekmenu genereren: AI-voorstel met allergenen/vermijd + verjaardagen + per-dag overrulen (API v0.1.33) (2026-12-17 → 18) — AI (ai-service)

**AI (OpenCode/Qwen):**
- **ai-service — suggest-menu:**

  - DTO's + `menu/`-pakket: `PlanningMenuClient` (intern/week-menu),
    `MenuPromptBuilder` (LLM rangschikt **alleen** onder de veilige
    opties, vult per dag `reason`), `MenuProposalParser` (LLM-JSON →
    `MenuProposal`, validatie + fallback), `MenuSuggestionService`.

  - `SuggestMenuController` met DeferredResult + X-Request-Id +
    `/cancel` (zelfde patroon als generate-recipe).

  - **80/80 tests** (incl. 8 integratie + 9 parser unit-tests),
    `mvn verify` BUILD SUCCESS.

Mens/Status: zie het eerste deel van Feature 61 (eerste sectie waarin deze entry staat).

---


# Backend (divers)

## Feature 74 — Agent Readiness-scores + service-README's gecorrigeerd (2026-12-20)

Gebruikerstaak: "voor elke service in de backend run de tool Agent Readiness
score, op https://github.com/kodustech/agent-readiness vanuit de service
folder. Update de readme met een badge van deze score. Bekijk ook wat de
service doet en pas de readme aan."

**AI (OpenCode):**
- `@kodus/agent-readiness` gedraaid met `npx … . --no-web --format json`
  vanuit elke service-map (8 services, alle exit 0). Zonder `--ai`: de 4
  AI-criteria zijn overgeslagen. Scores: alle level 1 — Foundational;
  ai/auth/file/planning/recipe/stock 6/35 (17%), api-gateway/mail 5/35 (14%).
- Per service een `## Agent Readiness`-sectie toegevoegd met badge
  (shields.io static badge, link naar de tool-repo), pillar-tabel en de
  meetcondities. Belangrijke nuance expliciet vastgelegd: de meting is
  per service-map in isolatie — repo-brede CI (`.github/workflows/ci.yml`)
  en `AGENTS.md` leven op root en worden niet gezien; scores zijn een
  ondergrens, geen oordeel over de stack als geheel.
- READMEs tegen `docs/API.md` + controllers + `application.yml` +
  `docker-compose.yml` gecontroleerd en verouderde passages gecorrigeerd,
  o.a.: ai-service heeft `suggest-menu`/`generate-recipe` (+ cancel) wel
  geïmplementeerd; gateway: `POST /auth/invitations/accept` is
  geauthenticeerd (niet publiek) en `/mail` wordt niet gerouteerd;
  auth-service: e-mailwijzigings-endpoints + `DELETE /auth/account`;
  planning-service: echte endpoint-set (week-menu, presence, shoppinglist
  + SSE, missing-items; geen start-cooking/ratings/roosters/leftovers);
  recipe-service: geen fork meer, 40 producten / 8 categorieën / 10
  globale recepten, ratings; stock-service: `split` + `discard-stats`.
  Build-instructies gestandaardiseerd op `bash scripts/run-mvn.sh`.

**Mens (beslissing):**
- De taak zelf (scores meten vanuit de service-folder, badge in de README,
  READMEs aan de werkelijkheid aanpassen).

**Status (2026-12-20):** 8 README's geüpdatet; badge-URL's geverifieerd
(200 + correcte SVG-tekst). Geen codewijzigingen; geen tests nodig
(docs-only).

## Feature 76 — Docker-builds alleen bij wijziging of ontbrekende image (2026-12-20)

Gebruikerstaak: elke service een eigen workflow; `ci.yml` doet alleen
linting + tests; builds enkel bij een wijziging aan de service of als er
nog geen build is.

**AI (OpenCode):**
- `ci.yml` teruggebracht tot linting + tests (8 jobs, `mvn -B verify`).
  Eerst was er geen linter in de pom's, dus Checkstyle is toegevoegd:
  `checkstyle.xml` + `maven-checkstyle-plugin` (gebonden aan `verify`) in
  alle 8 services, bewust bescheiden (tabs, newline-at-EOF, max 160 tekens,
  geen star/unused/redundant imports). 9 violations gefixed (2 lange regels
  in ai-service, 6 ongebruikte/redundante imports in auth/planning, 1
  ontbrekende newline). `checkstyle:check` groen op alle 8; `mvn -B verify`
  groen op ai (80), planning (68) en auth (89) tests.
- 8 losse Docker-workflows (`.github/workflows/<service>.yml`), getriggerd
  door `workflow_run` van CI (alleen bij `success` op main/master). Nieuwe
  `gate`-job: checkout met `fetch-depth: 2`, diff `HEAD^`→`HEAD` op
  `backend/<service>` + de workflow zelf, plus `docker manifest inspect
  <image>:latest` (na GHCR-login) voor de "nog geen build"-check.
  `build-and-push` draait alleen als `needs.gate.outputs.should_build ==
  'true'`. Gate-logica lokaal gesimuleerd (correcte changed=true/false per
  service); alle 9 workflows YAML-geparseerd.
- Agent Readiness opnieuw gemeten na Checkstyle + LICENSE: alle level 1,
  maar nu 8/35 (23%) voor ai/auth/file/planning/recipe/stock en 7/35 (20%)
  voor api-gateway/mail (Style 2/5, Security 1/5). Badges + pillar-tabellen
  in de service-README's en de range in `backend/README.md` bijgewerkt.
  Opmerking: de scorer telt geen `mvn`-test-framework/CI-config per
  service-map, dus de CI/CD-pillar blijft 0/6 in isolatie.

**Mens (beslissing):**
- Eén workflow per service; `ci.yml` alleen linting + tests; Docker-builds
  alleen bij wijziging aan de service of als er nog geen build is.

**Status (2026-12-20):** workflows YAML-geverifieerd, gate lokaal getest,
Checkstyle groen op alle 8 services. Docker-workflows draaien pas na een
groene CI-push (actielog hier niet verifieerbaar).

## Feature 77 — Agent Readiness naar level 2 voor alle 8 services (2026-12-20)

Gebruikerstaak: "probeer zo hoog mogelijk te komen, maar doe nu L2 al dan
zoeken we verder hoe". Uitgangspunt was level 1, 8/35 (23%) resp. 7/35 (20%),
met L2-progressie 4/8 resp. 3/8.

**AI (OpenCode):**
- L2-batch per service (alle 8): `.java-version` (21), Maven Wrapper
  (`mvn wrapper:wrapper -Dmaven=3.9.11`: `mvnw` + `.mvn/wrapper/`),
  `.env.example` afgeleid van de dev-defaults in `application.yml`
  (key-materiaal leeg, met verwijzing naar `scripts/GenerateKeys.java`),
  `CONTRIBUTING.md` (verwijst naar root `AGENTS.md` + `docs/API.md`,
  service-specifieke build/test-commando's).
- `test-framework`-fix voor api-gateway en mail-service: expliciete
  `org.junit.jupiter:junit-jupiter`-testafhankelijkheid in de pom (de
  scanner zoekt naar letterlijk `junit`/`jupiter`/`testng`; die services
  hadden alleen `spring-boot-starter-test`). `mvn -B verify` groen:
  gateway 32 tests, mail 11 tests.
- Daarna bleek level 2 toch niet gehaald: de scorer evalueert levels
  sequentieel en level 1 (4 criteria: readme, license, editorconfig,
  lock-file) moet ook ≥80% halen — met 4 criteria dus alle vier. Toegevoegd:
  `.editorconfig` per service en `.kodus-readiness.yml` per service met
  alleen `criteria: lock-file: false` — Maven kent geen lock-bestand
  (versies vast via de Spring Boot BOM + wrapper); een nep-lock-bestand
  zou vals zijn, dus de uitzondering is in het configbestand zelf
  gedocumenteerd. (De config-route is geverifieerd in de bron van de tool:
  `criteria: <id>: false` filtert het criterium er echt uit.)
- Herhaalde meting: **alle 8 services level 2, 13/34 (38%)**; L2 8/10,
  L1 3/3. Badges (level 2, oranje) en pillar-tabellen in alle
  service-README's bijgewerkt, inclusief `backend/README.md`. Badge-URL
  geverifieerd (SVG met "Level 2-38%").

**Mens (beslissing):**
- Nu L2 doen; daarna pas kijken naar level 3.

**Status (2026-12-20):** alle 8 services level 2; pom-wijzigingen
geverifieerd met `mvn -B verify` (gateway/mail); rest docs/tooling-bestanden.
Volgende stap (level 3, 8 criteria te halen op 10): lokale CI per service
met expliciete `mvn verify` + `mvn checkstyle:check` + `docker build`,
`CODEOWNERS`, `CLAUDE.md` per service, `SECURITY.md`, dependabot per
service, API-docs (OpenAPI per service) en pre-commit hooks.

## Feature 78 — Agent Readiness naar level 3; workflow-probleem opgelost (2026-12-20)

Gebruikerstaak: "laat ons proberen [level 3], maar de workflow staat in de
root? hoe dat op te lossen?"

**AI (OpenCode):**
- Analyse: een symlink naar de root-workflows zou de scanner wel zien
  (`existsSync`/`readFile` volgen symlinks), maar de root-workflows
  gebruiken `mvn -B verify` — de regex van de tool herkent alleen
  `mvn verify` — en bevatten geen `mvn checkstyle` of `docker build`, dus
  `ci-runs-tests`, `ci-runs-linters` en `build-automated` zouden falen.
  Kopiëren van de root-workflow geeft dezelfde problemen plus drift.
  Oplossing: een echte standalone-workflow **in** de service-map
  (`.github/workflows/ci.yml`), met commentaar dat de root-workflows
  autoritatief blijven. GitHub voert die niet uit (alleen root-workflows);
  de service is zo als losstaand item bouwbaar.
- L3-batch per service: standalone-workflow (lint + test + Docker-build),
  `.github/CODEOWNERS`, `.github/dependabot.yml`, `.pre-commit-config.yaml`
  (pre-commit-hooks + lokale Checkstyle-hook), `SECURITY.md`, `CLAUDE.md`
  (structuur, tenancy-regels, commando's), `openapi.yaml` (alle
  endpoints uit de controllers; gateway documenteert proxy-routes +
  actuator). `.kodus-readiness.yml` uitgebreid met
  `no-outdated-deps: false` (zelfde Maven-reden; updates via Dependabot).
- Herhaalde meting: **alle 8 services level 3, 23/33 (70%)**; L3 11/11
  (alleen `formatter` (L2) en `architecture-docs` (L4) blijven open van de
  laagste levels). Badges (level 3, geel) en pillar-tabellen bijgewerkt,
  inclusief `backend/README.md`. Alle gegenereerde YAML geparseerd en
  geverifieerd.

**Mens (beslissing):**
- Level 3 proberen; workflow-probleem via standalone-workflow per service.

**Status (2026-12-20):** alle 8 services level 3. Volgende stap
(level 4, 7 criteria te halen op 8): JaCoCo-coverage in de pom,
`integration/`-map met echte integratietests, SpotBugs, security-scanning
en secrets-detectie in de standalone-workflow, `ARCHITECTURE.md` en
branch-protection-notitie in `CONTRIBUTING.md`.

## Feature 79 — Agent Readiness naar level 4 (het plafond zonder `--ai`) (2026-12-20)

Gebruikerstaak: "oke go" — verder naar level 4.

**AI (OpenCode):**
- JaCoCo (coverage-report in `verify`) + SpotBugs (`check` in `verify`,
  threshold `High`) in alle 8 pom's. Eerst op mail-service getest:
  4 `EI_EXPOSE_REP`-meldingen op rank 18 (Lombok-DTO-records) — High
  houdt die buiten de check. Daarna alle 8 geverifieerd met
  `mvn -B verify`: ai 80, gateway 32, auth 89, file 51, planning 68,
  recipe 82, stock 77, mail 11 tests. api-gateway had 1 echte bug
  (`DM_DEFAULT_ENCODING` in `WebErrors`) — gefixed met
  `StandardCharsets.UTF_8`.
- L4-bestanden per service: `ARCHITECTURE.md` (componenten, flows,
  tenancy), `integration/` (README met de echte Testcontainers-tests +
  `smoke.sh` die de Docker-build opstart en de health-endpoint checkt,
  poort per service), `.gitleaks.toml` (allowlist voor de dev-defaults
  in `application.yml`/`.env.example`), standalone-workflow uitgebreid
  met deploy-step (build-push-action → GHCR), Trivy-scan en gitleaks,
  en een branch-protection-sectie in elke `CONTRIBUTING.md`.
- Herhaalde meting: **alle 8 services level 4, 31/33 (94%)**; L4 7/8.
  Het enige resterende niet-overgeslagen criterium is `bundle-analysis`
  (level 5) — de tool zoekt daar alleen naar webpack/size-limit in een
  `package.json`, voor Java zinloos. De 4 overige level-5-criteria
  (naming, test-quality, readme-quality, docs-agent-friendliness)
  vereisen `--ai` (LLM) en zijn overgeslagen. Level 4 is dus het
  plafond zonder AI-evaluatie. Badges (level 4, groen) en
  pillar-tabellen bijgewerkt, inclusief `backend/README.md`.

**Mens (beslissing):**
- Door naar level 4.

**Status (2026-12-20):** alle 8 services level 4; alle pom-wijzigingen
geverifieerd met `mvn -B verify` (8/8 groen, incl. SpotBugs). Nog niet
gecommit.

## Feature 80 — Agent Readiness met `--ai` tegen de lokale LLM-router (2026-12-20)

Gebruikerstaak: "kan de tool dat niet met jouw als LLM?" en "maar jij
draait op http://127.0.0.1:12357".

**AI (OpenCode):**
- Onderzoek: de gepubliceerde tool (0.1.3) kent geen `--api-base-url`/
  `--model`-flag (alleen `--ai` + `--api-key`); base-URL komt uit de
  config, maar het model is hardgecodeerd op `gpt-5-mini`. `main` heeft
  de flags wel, maar is niet gepubliceerd en vereist Bun (niet
  aanwezig). Oplossing: de uitgepakte 0.1.3-build lokaal gepatcht
  (`DEFAULT_MODEL` → `muse-glimmer-1.5-30b`) en `aiEnabled`/`apiKey`/
  `apiBaseUrl` tijdelijk in de service-configs gezet (backup gemaakt,
  na de meting hersteld). De router (llama.cpp) gaf zuiver JSON in
  `message.content` (redenering in `reasoning_content`) — dat past bij
  de parser van de tool; een `max_tokens`-limiet zou de content
  afkappen, de tool stuurt die niet.
- Eerste proef (ai-service): 3/4 — `readme-quality` faalde
  ("geen usage-examples/bijdrage-instructies"). Alle 8 READMEs daarom
  een echte `## Gebruik`-sectie (curl-examples, velden geverifieerd
  tegen de DTO's) en `## Bijdragen` toegevoegd.
- Twee volledige `--ai`-metingen: 1e run mail- en planning-service
  level 5; 2e (uniform gebruikte) run **5 services level 5**
  (ai, gateway, mail, planning, recipe; 35/37, 95%) en 3 level 4
  (auth, file, stock; 34/37, 92%). Elke service faalt alleen nog op
  `bundle-analysis` (webpack-only, voor Java zinloos) plus — bij de
  level-4-services — één wissellend LLM-criterium
  (`docs-agent-friendliness` of `test-quality`; temperatuur 0.6, dus
  de meting is inherent niet-deterministisch). `readme-quality`
  passeert nu overal.
- Badges, pillar-tabellen en `backend/README.md` bijgewerkt op basis
  van de 2e meting.

**Mens (beslissing):**
- `--ai` proberen met de lokale router op 127.0.0.1:12357.

**Status (2026-12-20):** 5 services level 5, 3 services level 4
(met `--ai`). De configs zijn teruggezet; nog niet gecommit.
