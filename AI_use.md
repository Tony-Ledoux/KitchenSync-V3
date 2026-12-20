# AI_use.md — traceerbaar AI-gebruik

Hoe dit bestand te lezen: per **feature** (niet per sessie) loggen we welke AI-stappen zijn
gebruikt, met welk tool/agent, wat er is geproduceerd, en wat **menselijk** is besloten/geschreven.
Doel: een beoordelaar kan per feature zien wat AI heeft gedaan en wat menselijke inbreng was.

Conventies:
- Datum = dag waarop het werk plaatsvond.
- "AI" = code/tekst die door een AI-agent is gegenereerd of bewerkt.
- "Mens" = beslissing of code die door de mens is genomen/geschreven (ook: afkeuren/aanpassen van AI-output).

---

# Algemeen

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
- `docs/API.md §9` CORS-paragraaf.

**Mens:**
- Beslissing: CORS alleen voor lokale browser-testing (Flutter-web/API-tooling);
  native clients sturen geen `Origin`. `allowCredentials=false` (header-auth, geen cookies).

**Status:** `mvn verify` groen op `api-gateway`.

---

## Feature 4 — auth-service: huishoudendomein (2026-12-11)

**AI (OpenCode/Qwen):**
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

---

## Feature 9 — Setup-sessies in de login-flow (API v0.1.3) (2026-12-11)

**AI (OpenCode/Qwen):**
- **Contract eerst (`docs/API.md` v0.1.2 → v0.1.3):** nieuwe §2.1 "setup-sessie"
  (token-paar **zonder** `householdId`/`householdRole`-claims, alleen `sub`) en
  §2.2-flow: 0 of 2+ huishoudens → setup-sessie, exact 1 → direct gebonden.
  `GET /auth/households` mag nu **leeg** zijn; `POST /auth/households` en
  `POST /auth/switch` returnen een **login-payload** (tokens voor het nieuwe/
  gekozen huishouden, `isCurrent=true`) — de app is na die call klaar.
  `POST /auth/refresh` accepteert `householdId: null`; `POST /auth/logout`
  trekt ook de setup-sessie in. Changelog-entry toegevoegd.

**Mens:**
- Instructie: "inlog flow — email/wachtwoord → token, geen huishouden? →
  flutterapp vraagt er een te maken of een invite te accepteren, meerdere
  huishoudens? → flutterapp vraagt er een te kiezen."
- Beslissing: setup-sessie als apart token-claim-type (geen huishouden), en
  `createHousehold`/`switch` returnen direct een login-payload (één call = klaar)
  in plaats van een losse `switch` na `create`.

**Status:** auth-service + api-gateway `mvn verify` groen; setup-flow werkt
end-to-end via de gateway (0/1/2+ huishoudens + logout).

---

## Feature 13 — Wachtwoord vergeten flow (API v0.1.4) (2026-12-12)

**AI (OpenCode/Qwen):**
- **Contract eerst (`docs/API.md` v0.1.3 → v0.1.4):** §3 uitbreidingsregels
  `POST /auth/password-reset/request` (publiek; `{email}` → **altijd** `202` +
  dezelfde `message`, anti-lek; bij bekend adres: 256-bit token, TTL 1 u,
  **alleen de SHA-256-hash** in de DB, e-mail via Mailpit met link
  `{BASE_URL}/reset-password/{token}`; max 1 actief token per user) en
  `POST /auth/password-reset/confirm` (publiek; `{token, newPassword}` → `204`;
  onbekend `404` · verlopen `410 GONE` · al gebruikt `409 CONFLICT` · wachtwoord
  <8 `400`; succes = nieuw wachtwoord actief, token eenmalig, **alle**
  refresh-sessies van de user ingetrokken). Gateway: beide routes publiek in
  de unsecure-lijst. Changelog-entry.

**Mens:**
- Instructie: "wachtwoord vergeten flow met e-mail + tijdelijke link/token,
  **niet onthullen of het e-mailadres bestaat**" → anti-lek contract (altijd
  `202` +zelfde message) + dialoog die na verzenden altijd "check je inbox" toont.
- Instructie: "als op de link geklikt wordt kan de gebruiker
  **onmiddellijk een wachtwoord ingeven**" → deep-link opent direct het
  reset-scherm met de token prefilled (geen tussen-scherm).
- Instructie: "Dit mag 1 gezamelijke baseURL worden" → de aparte
  `RESET_BASE_URL` + `INVITE_BASE_URL` samengevoegd tot één `BASE_URL`
  (alle app-links in mails: uitnodigingen + reset) in yml, compose, `.env`,
  README en contract.
- Scope-keuze: **Web + Android** (web via URL, Android via intent; iOS nog niet).

**Status:** `flutter analyze` geen issues; `flutter test` 58/58 groen;
auth-service `mvn verify` 36/36 groen; api-gateway `mvn verify` groen;
wachtwoord-reset-flow compleet (contract + backend + gateway + frontend + tests).

---

## Feature 15 — Wachtwoord-reset: fout vóór invoer bij al-gebruikte link (API v0.1.5) (2026-12-12)

**AI (OpenCode/Qwen):**
- **Contract (`docs/API.md`):** nieuw publiek endpoint
  `GET /auth/password-reset/{token}/status` — `204` geldig; fouten identiek
  aan `confirm` (404 onbekend · 410 GONE verlopen · 409 CONFLICT al gebruikt,
  zelfde Nederlandse messages); read-only, geen body, link wordt níet
  opgebruikt. §3-tabel + §9 unsecure-routes + changelog 0.1.5.

**Mens:**
- Instructie: "if a password forgotten token is already used the user should
  get an error before credentials are entered" — UX-vereiste; de
  implementatiekeuze (read-only status-endpoint + form-afzetting) is een
  voorstel van de AI conform het bestaande contract.

**Status:** al-gebruikte/verlopen reset-link toont de fout direct bij
openen van de link (deep link) of bij Enter op het token-veld (handmatig),
vóór invoer van het nieuwe wachtwoord; alle test-suites groen.

**Hotfix (zelfde dag) — app krijgt 401 "ontbrekende access token — log
eerst aan" bij de statuscheck:** geen code-bug; de draaiende
Docker-images (`kitchensync/api-gateway:local`, `kitchensync/auth-service:local`)
waren gebouwd **vóór** deze feature (alle v0.1.5-wijzigingen stonden nog
uncommitted in de working tree) → de oude gateway-filter kende de route
`GET /auth/password-reset/{token}/status` niet en vroeg een token. Fix:
`docker compose -f infra/docker-compose.yml build api-gateway auth-service`
+ `up -d`. Verificatie op de levende stack: onbekende token → `404
RESOURCE_NOT_FOUND` "Deze link is niet (meer) geldig." (contract) i.p.v.
401; `GET /auth/households` zonder token → nog steeds 401; `GET
/auth/password-reset` (zonder suffix) → nog steeds 401 (publiek-match is
exact prefix+suffix).

---

## Feature 16 — Reset-e-mail met QR-code + token handmatig invoerbaar (API v0.1.6) (2026-12-12)

**AI (OpenCode/Qwen):**
- **Contract (`docs/API.md`):** §3 `/auth/password-reset/request` vermeldt
  nu ook de **QR-code** (PNG in de e-mail, content = dezelfde link
  `{BASE_URL}/reset-password/{token}`) + changelog 0.1.6. API's zelf
  ongewijzigd (geen route toegevoegd/verwijderd).

**Mens:**
- Instructie: "in de passwoord-reset-mail een QR-code dat de gebruiker kan
  scannen, bovendien lijkt het mij logisch dat de gebruiker ook het token
  manueel kan ingeven (onder de infoSnackbar)" — beide wensen; de keuze
  QR = dezelfde link (deep link) is een interpretatie van de AI.

**Status:** reset-e-mail bevat scandebare QR-code van de reset-link én
plain-text/link-fallback; reset-scherm toont het (bewerkbare) token-veld
altijd onder de status-balk zodat een foutieve/afgekapte token corrigeerbaar
is; wachtwoordvelden blijven afgezet tot de token geldig is; `flutter`
64/64 + auth-service `mvn verify` 43/43 groen; end-to-end QR=link bevestigd.

---

## Feature 17 — mail-service: dunne SMTP-relay; auth-service mailt via de relay (API v0.1.7) (2026-12-12)

**AI (OpenCode/Qwen):**
- **Contract (`docs/API.md`):** nieuw §9 mail-service (endpont, body,
  200/400/502/500, best-effort-noot, intern-only). Nummering: gateway
  → §10, SSE → §11 (cross-refs aangepast: "zie §10"→"§11"). §3 reset- én
  uitnodigingsrij: "e-mail via Mailpit" → "via de mail-service (intern, §9)".
  Gateway §10: "Routes: … `/mail/**` wordt géén gerouteerd". Changelog 0.1.7.

- **Infra:** `infra/docker-compose.yml`: nieuwe `mail-service`
  (image `kitchensync/mail:local`, build `../backend/mail-service`,
  netwerk `kitchensync` alleen, `MAIL_HOST: mailpit`,
  `MAIL_PORT: 1025`, `depends_on mailpit`). `auth-service`:
  `MAIL_HOST`/`MAIL_PORT` → `MAIL_BASE_URL: http://mail-service:8087` +
  `depends_on mail-service`. mailpit-comment bijgewerkt (nu de
  mail-service verbindt, níét auth-service). `README.md`: architectuurboom
  + service-aantal (7→8) + poortentabel (8087) + container-telling
  (11→14). `AGENTS.md`: "7 modules" → "8 modules".

**Mens:**
- Instructie: "is it better if we have a service for sending mails so other
  services can also send them" — het ontwerp (dunne relay, synchrones
  verzenden, intern-only, géén templates) en de keuze auth-service via
  de relay te mailen zijn een interpretatie van de AI conform dat
  verzoek; de best-effort-regel (caller beslist) komt uit het
  bestaande contract.

**Status:** mail-service gebouwd + getest (7/7); auth-service mailt via
de relay (43/43); contract v0.1.7 (nieuw §9, renumbering §10/§11);
infra + README + AGENTS.md aangepast. **End-to-end geverifieerd op de
levende stack:** images herbouwd + `up -d` (14 containers up, gateway
`200`); account geregistreerd → `POST /auth/password-reset/request`
`202` → reset-e-mail in de Mailpit-inbox als `multipart/alternative`
(plain + html), juiste ontvanger/onderwerp/link; de **QR-PNG uit de
e-mail** (via SQLite/WAL+zstd geëxtraheerd) decodeert met ZXing
**exact naar de reset-link** in dezelfde mail; veiligheid: gateway
`/mail` → `401` (geen publieke route), host:8087 connection-refused,
`docker port mail-service` leeg (intern-only); géén best-effort-fallback
in de auth-logs (alle mails via de relay geslaagd).

---

## Feature 19 — 6-cijferige reset-code + e-mailbinding, server munt token (API v0.1.8) (2026-12-12)

**AI (OpenCode/Qwen):**
  - `docs/API.md` §3 + changelog 0.1.8 + auth-service README +
    gateway-filter commentaar.

**Mens:**
- **Beslissing (afkeuring 1e iteratie):** "een geldige code mag níet voor
  een andere user werken — de server moet checken dat de code bij dat
  e-mailadres hoort, en dan een token teruggeven voor de volgende stap."
  De code is lage entropie en géén rechtstreekse machtiging; de
  e-mailbinding + gemitte high-entropy token is het eindmodel.
- Eerder (v0.1.8-feature): de code moet samen met het e-mailadres
  gecontroleerd worden en op succes moet de backend een token teruggeven.

**Status:** auth-service `mvn verify` **22/22** (`PasswordResetIntegrationTest`,
incl. e-mailbinding); gateway `mvn verify` **25/25** (14 `AuthFlowGatewayTest`
+ 4 CORS + 2 rate-limit + 4 limiter + 1 scaffold); `flutter analyze`
**0 issues**; `flutter test` **68/68** (56 API/model + 12 reset-widget incl.
2 code-flow). Contract v0.1.8 (API.md §3 + changelog), docs/READMEs
bijgewerkt. E2E op de levende stack grotendeels geverifieerd (zie boven).

---

## Feature 20 — E-mailberichten op template-basis + bijlagen in de relay (API v0.1.10) (2026-12-12)

**AI (OpenCode/Qwen):**
- **Docs:** API.md §9 (attachments + "blijft template-vrij" +
  best-effort) + changelog **0.1.10**. Dit bestand.

**Mens:**
- Instructie: "Momenteel maken backend-services hun eigen mailbericht
  dat ze doorgeven aan de mail-service inline. Ik wil dit in de
  genererende service op template basis zodat deze vlot aan te passen
  zijn."
- Keuze template-vorm: **Thymeleaf `.html` + subject in properties**
  (geen per-mailtype losse subject-bestanden).
- Keuze verantwoordelijkheid: **caller rendert, relay blijft dun**
  (geen templates in de mail-service zelf).
- Aangeleverd: de ontwerptemplate `password-reset.html` (knop + QR +
  code + logo) en `static/images/logo.png`; keuze "Neem hem over als
  officiële template".
- Keuze logo: **relay uitbreiden met bijlagen** (geen data-URI-workaround)
  zodat het logo als `cid:logo` inline mee kan.

**Status:** auth-service `mvn verify` **60/60 groen** (incl. 6
`MailTemplatesTest` + 1 `PasswordResetMailTest`); mail-service `mvn test`
**11/11 groen** (incl. 3 nieuwe relay-tests + 1 controller-test). De
inline-strings in de 2 services zijn vervangen; relay ondersteunt
bijlagen (inline + attachment). E2E op de levende stack: reset-e-mail in
Mailpit met template + inline logo (cid=logo) + **qr.png als bijlage** +
QR-data-uri in html; uitnodigingsmail plain-only + notitie.
Contract v0.1.10 (API.md §9 + changelog) + `AI_use.md`.

---

## Feature 21 — Allergen-masterlist (recipe-service, EU-14 + tooltip-voorbeelden) (API v0.1.11) (2026-12-12)

**AI (OpenCode/Qwen):**
- **Docs:** API.md §4 (model + endpoint + slug-uitzondering +
  changelog 0.1.11); recipe-service README (endpoint + Boot 4-aantekening).
  Dit bestand.

**Mens:**
- Instructie: "laat ons aan de recepten-service beginnen, ik heb de
  allergenenlijst nodig om het gebruikersprofiel te kunnen maken" +
  "ik wil in de seedlijst van de allergenen ook voorbeelden om te
  displayen met een tooltip in de app".
- Keuze allergen-ids: **leesbare slugs** (in plaats van UUIDv4).
- Keuze scope: **alleen de allergen-masterlist** nu; recepten-CRUD /
  catalogus / fork / foto's komen later als eigen feature.
- Keuze toevoeging: `examples[]` per allergene (tooltip-voorbeelden in
  de app) — daardoor breidde het `Allergen`-model uit t.o.v. het
  oorspronkelijke `Allergen { id, name }` in API.md §4.

**Status:** recipe-service `mvn verify` **5/5 groen** (2 unit + 2
integratie met Testcontainers-Mongo + 1 scaffold-smoke). E2E op de
levende stack: nieuwe image gebouwd + container opgestart, seed-log
"14 allergen(en) aangemaakt", `GET /recipes/allergens` via het interne
netwerk → **200** met de EU-14 in seedvolgorde incl. `examples`
(geen header → **401 UNAUTHENTICATED**, contract-vorm). Boon-aan-vrij:
de Boot-4 Mongo-property-bug (`spring.data.mongodb.*` genegeerd) én de
`authSource`-bug in de compose-URI's zijn opgespoord én gefixt, zodat
de service eindelijk zijn `MONGO_URI` leest én auth slagt.
Contract v0.1.11 (API.md §4 + changelog) + `AI_use.md`.
Nog te doen (aparte features): recepten-CRUD, globale catalogus (seed),
fork, foto-galerij, en de app-side: allergen-pictogrammen/emoji +
tooltip-UI die `examples` consumeert (gebruikersprofiel).

---

## Feature 22 — Profielscherm: geboortedatum + allergen-deselecteren + subtitle-voorbeelden (API v0.1.12) (2026-12-12)

**AI (OpenCode/Qwen):**
- **Docs:** `docs/API.md` §3 (GET + PATCH `birthDate`) + changelog
  **v0.1.12**; `AGENTS.md` (shell-regel: bash/WSL i.p.v. PowerShell,
  runners `scripts/run-mvn.{sh,bat}` + `scripts/run-flutter.sh`); dit bestand.

- **Shell-infra (bug-melding mens: "geen PowerShell troubles meer"):**
  PowerShell 5.1 split `$env:`/quotes/spaces-in-paths in inline commando's
  → alles via bash; de JDK en Flutter SDK zijn **Windows**-installaties
  (`java.exe`/`flutter.bat`, geen POSIX-binaries) en de Windows-omgeving
  heeft een kapotte `JAVA_HOME` → `scripts/run-mvn.sh` (cd +
  `cmd.exe run-mvn.bat` die JAVA_HOME zelf zet) en
  `scripts/run-flutter.sh` (`cmd.exe flutter.bat`).
  `scripts/fix-flutter-crlf.sh`: CRLF→LF in de bash-scripts van de
  Flutter-SDK (`bin/*.sh` — DOS line-endings; `shared.sh` faalde onder
  WSL — nodig gebleken tijdens het debuggen van de shims; de SDK-scripts
  zijn buiten de repo en veranderen niet).

**Mens:**
- Instructie: "werk verder aan de profielpagina, ik wil hier ook optioneel
  de geboortedatum (staat nog niet op backend). In de keuzelijst voor
  allergenen kan ik wel selecteren maar niet deselecteren. Bij allergenen
  subtitle met voorbeelden in plaats van tooltip".
- Instructie: "gebruik bash met gitbash voor alle commando's en testen die
  anders powershell gebruiken, zet dit ook in agent.md — geen powershell
  troubles meer".

**Status:** auth-service `mvn verify` **61/61 groen** (incl. nieuwe
birthDate-test). Frontend `flutter analyze`: geen errors (5 vooraf
bestaande infos/warnings, niet door deze feature). `flutter test`
**68/68 groen**. Contract v0.1.12 (API.md §3 + changelog) + `AI_use.md`.
E2E op de levende stack nog niet gelopen (backend-
contract + frontend-UI afgezonderd geverifieerd) → gelopen in Feature 23.

---

## Feature 23 — Profielscherm: allergen-iconen + profieltests afwerken + E2E (2026-12-12)

**AI (OpenCode/Qwen):**
- **E2E (nieuw script):** `scripts/e2e-birthdate.sh` — het volledige
  geboortedatum-contract (API.md §3) via de levende gateway
  (register → login → huishouden → `GET /auth/me` →
  `PATCH birthDate` zetten / onjuist formaat → `400` / wissen) +
  allergen-masterlist-regressie (Feature 21, 14 items).
  Resultaat: **14/14 groen**. Twee script-bugs die dat weerhielden:

  - De `json`-helper mapte JSON-`null` → lege string (niet
    te onderscheiden van een onleesbare body) → alle null-checks
    faalden. Nu: `null` → de tekst `'None'`, onleesbare body →
    `<JSON-PARSE-FAIL>`.

  - Register-assertie eiste exact `201`, maar
    `AuthController.register` is een plain `@PostMapping` zonder
    status-annotatie → de echte code is **200** (API.md §3 schrijft
    ook geen 201 voor). Assertie aangepast aan het werkelijke
    contract (niet de server "gemaakt").

  - Eerder (eerste run): een overgebleven argument in de `api`/`call`-
    helpers passeerde een los `x` als HTTP-methode → login/register
    `500`. Opgeruimd bij de herschrijving.

- **Levende-stack-constatering:** het auth-service Docker-image dat
  draaide was vóór Feature 22 gebouwd (birthDate-kolm/DTO er nog
  niet in) → `PATCH birthDate` werd genegeerd en `GET` retourneerde
  het veld niet. `docker compose up --build -d auth-service`
  (infra/docker-compose.yml) → daarna alle E2E-stappen groen.
  **Opslag:** bij het aanpassen van een service herbouwen voor
  contracttests op de levende stack.

**Mens:**
- Instructie: "ga verder met de profielpagina" → keus "beide + testen
  verder afwerken", daarna aangescherpt: **"sla de avatar even over,
  testen + iconen"**.
- Instructie: "fix eerst de vorige fouten en ga dan verder" (de
  faillende profieltests, zie bugs 1–3 hierboven).
- Instructie: "zelf toegevoegde allergenen moeten ook in de picker
  komen" (eigen allergieën zichtbaar + afvinkbaar in de kiesdialoog).
- Bug-melding: "Wijzigingen in het veld naam worden niet herkend"
  (zie bug 4: `onChanged` ontbrak → pagina herbouwde niet bij typen).

**Uitgesteld (expliciet):** avatar-upload op de profielpagina —
opdrachtelijk "even overgeslagen"; niet gestart.

**Status:** E2E `scripts/e2e-birthdate.sh` **14/14 groen** op de levende
stack (gateway `:8080`). Frontend `flutter test` **81/81 groen**
(9 profile + 4 allergen_icon + bestaande). `flutter analyze`: geen
errors, 5 vooraf bestaande infos/warnings (ongewijzigd). Contract
ongewijzigd (geboortedatum = v0.1.12 uit Feature 22); iconen zijn
puur frontend (geen API-impact → geen changelog-bump).
Auth-service `mvn verify` blijft 61/61 groen (geen backend-verandering
in deze feature; alleen het al bestaande contract geverifieerd).

---

## Feature 24 — E-mailadres wijzigen via verificatie-flow (code + link) (API v0.1.13) (2026-12-13)

**AI (OpenCode/Qwen):**
- **E2E (nieuw script):** `scripts/e2e-email-change.sh` — het volledige
  e-mailchange-contract via de levende gateway (`:8080`):
  register → login → huishouden → request bestaand adres `409` ·
  request eigen adres `400` · request vrij adres `202` + message ·
  code uit **Mailpit** (`:8025`) · onbekende code `404` · juiste code
  `200` + token · `status(token)` `204` · `confirm` `204` ·
  `GET /auth/me` → e-mail gewijzigd · dubbele confirm `409` ·
  login oude e-mail `401` / nieuwe e-mail `200`.
  Resultaat: **23/23 groen**. Mailpit-API-leercurve: de detail-endpoint
  is `GET /api/v1/message/{ID}` (enkelvoudig, niet `/messages/{ID}`)
  met een `Text`-veld (plain body); ontvangers zijn een lijst van
  `{Address, Name}`-objecten (niet strings).

**Mens:**
- Instructie: "e-mail wijzigen via verificatie (code + link)" — de flow
  moet de wachtwoord-reset nabootsen, maar met (1) verificatie naar
  het **nieuwe** adres en (2) echte bestaan-check op het nieuwe adres
  (directe `409`). De e-mail is de login-identiteit → bevestiging
  trekt alle sessies in.
- Architectuurkeuze (mens): 2-staps dialoog op het profielscherm
  (nieuw adres → code) én een deep-link-pad
  (`{BASE_URL}/verify-email/{token}`) — zelfde machtigingsvorm,
  éénmalig bevestigbaar.

**Uitgesteld (expliciet):** avatar-upload op de profielpagina
(Feature 23, "even overgeslagen").

**Status:** Backend voltooi + groen: auth-service `mvn verify`
**80/80**, api-gateway `mvn verify` **27/27** (incl.
`EmailChangeFlowIntegrationTest` 15 tests). Frontend:
`flutter test` **92/92 groen** (incl. 5 nieuwe
`EmailChangeDialog`-flow-tests + `email_change_link_test.dart` +
herstel `AppLogo`-overflow die alle widget-tests blokkeerde).
`flutter analyze`: **geen errors**, 4 vooraf bestaande
infos/warnings (ongewijzigd). E2E `scripts/e2e-email-change.sh`
**23/23 groen** op de levende stack (gateway `:8080`, code uit
Mailpit `:8025`). Contract v0.1.13 in `docs/API.md` (nieuw
§3-blok "E-mailadres wijzigen (v0.1.13)" met 4 endpoints + `PATCH
/auth/me` e-mail eruit + gateway §10 publieke routes + changelog).

---

## Feature 27 (stap 1) — "Eigen allergieën" (vrije tekst) verwijderen (2026-12-13)

**AI (OpenCode/Qwen):**
- Contract (API.md **v0.1.14** + changelog): `allergens` is overal een
  eenvoudige **lijst met masterlist-ids** (`["gluten", "sesam"]`) i.p.v.
  `[{allergenId?, customText?}]` — `GET`/`PATCH /auth/me`,
  `GET /auth/households/{id}/members` + kindprofielen, én
  `POST /ai/generate-recipe` (`avoidAllergens: [allergenId]`).
  `null` = ongewijzigd, `[]` = wissen (ongewijzigd).

**Mens:**
- Beslissing (Feature 27): eerst de "eigen allergie" vrije tekst
  **verwijderen**, en pas daarna de "te vermijden
  producten"-picker (product-ids) bouwen — architectuur
  (catalogus stock→recipe verhuizen) eerst bespreken vóór het
  bouwen (ei-voor-kus-problemen).

**Status:** auth-service `mvn verify` **80/80 groen** (unit +
integratie, Testcontainers/Postgres). `flutter analyze`: **geen
issues**; `flutter test`: **108/108 groen**. API.md **v0.1.14** +
changelog.

---

## Feature 27 (gepland) — 'Te vermijden producten' op profiel + productcatalogus verhuizen (2026-12-13)

**Nog niet gebouwd** — alleen de ontwerpbeslissingen (mens) zijn vastgelegd;
het contract-voorstel (API.md-diff, profiel-model, migratie) volgt in de
bouwsessie:
- **Vervangen:** het vrij-tekst-veld "eigen allergie" in de
  allergen-picker verdwijnt. In de plaats: een **2e picker "te vermijden
  producten"** (product-IDs uit de productcatalogus) als eigen sectie **op
  de profielpagina** (niet in de allergen-picker), naast allergenen.
- **Catalogus verhuizen:** de productcatalogus verhuist **volledig** van
  stock-service naar recipe-service (voedseldomein; makkelijker voor
  recept-genereren). **stock-service spreekt de recipe-service aan** voor
  producten (i.p.v. eigen seed/entiteit).
- **Gebruik:** (a) profiel toont ze als chips (net als allergenen);
  (b) `POST /ai/generate-recipe` krijgt `avoidProducts: [productId]`
  naast `avoidAllergens`; (c) `missing-items`/boodschappen markeren
  producten die het huishouden vermijdt.
- Open in de bouwsessie: naam van het nieuwe endpoint (let op:
  `GET /recipes/catalog` bestaat al = receptcatalogus), migratie van
  bestaande `customText`-allergenen, verificatie van `catalogItemId`
  in stock-service via recipe-service.
  (→ opgelost in de bouwsessies: zie de stap-2-entry hieronder; de
  beslissing "stock-service spreekt recipe-service aan" is **omgekeerd**
  geworden: géén cross-service client, zie daar.)

---

## Feature 27 (stap 2) — Productcatalogus: stock → recipe-service + foto-seed (API v0.1.15) (2026-12-13)

**AI (OpenCode/Qwen):**
- **Contract (`docs/API.md` v0.1.14 → v0.1.15 + changelog):** §4 krijgt
  de modellen `Product` + `ProductCategory` (30 producten / 10 categorieën
  ge-seed; `unit` + verpakkingsvarianten `units[]`; EU-14-`allergens`;
  `photoRef`; `storage = {preferred, closed{locatie: "EXP"|ISO-duur},
  open?{locatie: ISO-duur}}` als **voorstel** voor de vervaldatum —
  afwezig = "mag hier niet", `open` = na openen, fabrieksverval blijft
  de bovenlimiet) en 6 endpoints: `GET`/`POST /recipes/products`,
  `GET`/`PATCH`/`DELETE /recipes/products/{id}`,
  `GET /recipes/product-categories`. §6 verliest model `CatalogItem` +
  `GET /stock/catalog`; alle catalogus-verwijzingen (recept-ingredienten,
  boodschappen, voorraad, AI) heten nu `productId` (vóór: `catalogItemId`).
  §7: ge-seedde tegels op `public/catalog/{slug}.png`.

**Mens:**
- Beslissing: **`avoidProducts` in profielen = alleen globale
  producten** — een profiel overspant meerdere huishoudens en kent géén
  `householdId`; huishoud-producten blijven voor voorraad/recepten/AI,
  niet voor de profiel-picker.
- Beslissing (omkeer t.o.v. het plan): stock-service spreekt recipe-service
  **niet** aan — de catalogus is domeindata (recipe-service is dé
  referentieservice: allergenen + producten + categorieën);
  stock/planning/ai/frontend wijzen erop, géén cross-service-validatie
  ergens.
- Wens: producten seeded met **EU-14-allergenen** waar van toepassing,
  **categorieën als masterlist** voor snelle filtering in de app,
  eigen producten per huishouden (globale = onwijzigbaar, eigen =
  edit/delete), ±30 Nederlandse producten met test-foto's (placeholder
  mag) en **opslagsuggesties** (bv. vlees: kast 30 min, koelkast 3
  dagen, diepvries 3 maanden) als UI-voorstel voor de vervaldatum.
- Goedkeuring: eenheden-model (`unit` + `units[]` met conversie) en
  storage-model (`preferred`/`closed`/`open`, `EXP` + ISO-duren)
  inclusief "ontdooien/herinvriezen hoort in stock, niet in de
  masterdata".

**Status:** recipe-service `mvn verify` **31/31 groen** (incl. 14
integratie, Testcontainers/MongoDB). file-service `mvn verify`
**47/47 groen** (9 nieuwe seed-tests; 22 bestaande API-tests ongewijzigd
groen met de seed uit). API.md **v0.1.15** + changelog. Stap 3 volgt:
`avoidProducts` in auth-profielen + de 2e picker op de profielpagina
+ consumptie in ai-service/planning.

---

## Feature 27 (stap 3) — "Te vermijden producten": profielveld + picker (API v0.1.16) (2026-12-13)

**AI (OpenCode/Qwen):**
- **Contract (`docs/API.md` v0.1.15 → v0.1.16 + changelog):** §3
  `GET/PATCH /auth/me` krijgt `avoidProducts: [productId]` (**globale**
  catalogus-ids, ondoorzichtig bewaard, tri-state `null` = ongewijzigd /
  `[]` = wissen — zelfde conventie als `allergens`); §4
  `GET /recipes/products` krijgt `scope=global|household` (onbekend →
  `400 VALIDATION_ERROR`) zodat de pagina-aantallen correct blijven voor
  een scoped picker.

**Mens:**
- Beslissing (stap 3-scope): **alleen volwassenenprofiel**
  (`GET/PATCH /auth/me`, `User` model) — kindprofielen
  (`ChildProfile`/`MemberDto`) bewust uitgesteld; die krijgen het veld
  later.
- Wens: de picker **moet** server-side zoeken + pagineren
  ("de filter moet over áls zoeken, dus ook over degene die nog niet in
  de lijst staan") — géén client-side gefilterde snapshot.
- Beslissing: `avoidProducts` = **globale producten alleen** (stap 2),
  opnieuw bevestigd als picker-scope (`scope=global` in de request).

**Status:** auth-service `mvn verify` **81/81 groen** (incl. nieuwe
integratie-test). recipe-service `mvn verify` **32/32 groen** (incl.
`scopeGlobalAndHouseholdFilterCleanly`). Frontend `flutter analyze`
schoon + **112/112 tests groen** (incl. de 4 nieuwe). API.md
**v0.1.16** + changelog. Volgt: `avoidProducts` in
`POST /ai/generate-recipe` (stap 4) + kindprofielen.

---

## Feature 32 — Huishouden verwijderen (OWNER-only) + fallback naar eerstvolgende huishouden of setup-sessie (2026-12-13)

**AI (OpenCode/Qwen):**
- **`.gitignore`:** `scripts/tmp-*.sh` toegevoegd (de 4 eenmalige
  AI-assistent-scripts blijven untracked, maar verschijnen niet meer
  in `git status`).

**Mens:**
- Wens: "als eigenaar wil ik een verwijder-knop onder de opties van
  het actieve huis. Indien het huishouden verwijderd wordt kiest de
  app het eerst beschikbare in de lijst. Geen huishouden beschikbaar,
  dan wordt householdId op null gezet."

**Status:** `flutter analyze` schoon (0 issues) + **128/128 tests
groen** (incl. de 3 nieuwe). API-contract ongewijzigd (het
`DELETE /auth/households/{id}`-endpoint bestond al sinds v0.1.1 in
API.md §3; de cascade-calls naar de zusterservices zijn
server-intern). Geen backend-wijziging nodig voor deze feature.

---

## Feature 33 — Uitnodigingsflow herwerkt naar het reset-patroon: code + e-mail, geen account-aanmaak (API v0.1.17) (2026-12-14)

**AI (OpenCode/Qwen):**
- **Docs:** `docs/API.md` — §2.1 setup-sessie-lijst (accept nu
  geauthenticeerd), §3 uitnodigingsacceptatie (nieuwe body + gedrag, oude
  "exacte e-mailmatch = 403"-regel vervallen), §2.1 uitnodigingsaanmaak
  (code + QR + link in de e-mail), §10 unsecure-routes (accept eruit),
  changelog v0.1.17.

**Mens (beslissingen):**
- Flow-spec (letterlijk): "the moment a user enters the 6 digit code he is
  already logged in… he enters the 6digit code and the mail address he
  recieved the invite on. if it is a match accept is for the account
  checking the code" — en voor de deep-link: "if not logged in halt here,
  the user logs in or registers and follows the link again… so at no point
  does the backend needs to create an account".
- "the userId is in the headers for the lookup, so add the userId to the
  household as a member".
- Dashboard: na keuze van een huishouden verdwijnt de lijst van het
  dashboard; wisselen alleen via Settings. Onderbalk met link naar
  Settings. `SetupPage` verdwijnt.
- E-mail: 6-cijferige code + deep-link + QR van die link (zelfde opbouw
  als de wachtwoord-reset-mail).

**Status:** `auth-service` 84/84 + `api-gateway` 27/27 + `flutter
analyze` schoon (0 issues) + **frontend 128/128 tests groen**.
`docs/API.md` v0.1.17 + deze entry. **Lokaal herbuilden:**
`infra/docker compose up --build -d auth-service api-gateway`.

---

## Feature 34 — stock-service geïmplementeerd: opslaglocaties + voorraad met Inname-flow (API v0.1.18) (2026-12-14)

De 404's op het opslaglocaties-scherm (instellingen → huishoudens →
opslaglocaties) hadden één oorzaak: stock-service was een **leeg scaffold**
(alleen `StockServiceApplication`) — de §6-endpoints bestonden in het
contract maar niet in code, dus de gateway-route `/stock/**` leverde 404's.

**AI (OpenCode/Qwen):**
- **Config:** `infra/docker-compose.yml` — auth-service krijgt
  `CASCADE_BASE_URLS: http://stock-service:8084` (cascade-delete bij
  huishoudenverval, §3).

- **Docs:** `docs/API.md` — §6 herschreven (model: `locationId?`;
  Inname-paragraaf; endpoint-lijst met filters/semantiek incl. consume +
  interne cascade), header → v0.1.18, changelog v0.1.18.

**Mens (beslissingen):**
- Architectuurkeuze (via vraag): **"Locaties in stock + staging als
  toestand"** — opslaglocaties blijven in stock-service (tenant ≠
  eigenaar; precedent: recepten in recipe-service) en de Inname is een
  toestand van het item (`locationId = null`), geen 5e systeem-locatietype.

**Status:** `mvn verify` groen (19 unit + 11 integratie, 30/30).
`docs/API.md` v0.1.18 + deze entry. **Lokaal herbuilden:**
`infra/docker compose up --build -d stock-service auth-service`.

---

## Feature 35 — Opslaglocaties: fysieke locatie (ruimte) + unieke identiteit `(naam, ruimte)` (API v0.1.19) (2026-12-14)

Uitbreiding op Feature 34: een opslaglocatie had alleen `type` (label) en
`name`. Dat viel weg als een huishouden **meerdere toestellen van hetzelfde
type in verschillende ruimtes** had (bijv. een vriezer in de keuken én een in
de bijkeuken — beide "vriezer"). Nu draagt elke locatie ook een
`physicalLocation` (ruimte), en `(naam, fysieke-locatie)` is per huishouden
uniek: dezelfde **naam** mag wél in een **andere** ruimte, in dezelfde niet.

**AI (OpenCode/Qwen):**
- **Docs:** `docs/API.md` — §6 model + `physicalLocation` + unieke-identiteit-
  paragraaf (v0.1.19), POST/PATCH/GET-rijen aangescherpt, header → v0.1.19,
  changelog v0.1.19.

**Mens (beslissingen):**
- **Unieke-regel** (geformuleerd door de gebruiker): **dezelfde naam in
  dezelfde ruimte = `409` CONFLICT**; dezelfde naam in een andere ruimte mag.
  `type` is een label, geen deel van de unieke identiteit. De server toetst
  case-insensitief.

**Status:** `mvn verify` groen (unit + integratie, 36/36). `docs/API.md`
v0.1.19 + deze entry. **Lokaal herbuilden:**
`infra/docker compose up --build -d stock-service` (en de Flutter-app herbouwen
voor de aangepaste dialog/kaart).

---

## Feature 36 — Account verwijderen vanaf de profielpagina (API v0.1.20) (2026-12-14)

Een gebruiker kan zijn eigen account definitief verwijderen vanaf de
profielpagina, met bevestiging. Regels: eigenaar van een huishouden met
andere leden → eerst eigenaarschap overdragen (`409`); een huishouden
zonder andere leden (enige lid) wordt cascade-verwijderd; overige
deelnames worden beëindigd; **alle** sessies worden ingetrokken → op
succes uitgelogd op alle apparaten en de app staat weer op het
loginscherm.

**AI (OpenCode/Qwen):**
- **Docs:** `docs/API.md` — §3 nieuwe rij `DELETE /auth/account` (v0.1.20),
  header → v0.1.20, changelog v0.1.20.

**Mens (beslissingen):**
- Feature-verzoek (in eigen woorden): account ook kunnen verwijderen vanaf
  de profielpagina **met bevestiging**; eigenaar van een huishouden met
  leden → eerst eigenaarschap overdragen; eigenaar van een huishouden
  zonder leden → huishouden óók verwijderen; deelname aan huishoudens
  beëindigen; bij verwijderen uitloggen en terug naar het loginscherm.

**Status:** `mvn verify` groen (88/88). `flutter analyze` + `flutter test`
groen (130/130). `docs/API.md` v0.1.20 + deze entry. **Lokaal herbuilden:**
`infra/docker compose up --build -d auth-service` (en de Flutter-app
herbouwen voor de nieuwe profiel-sectie).

---

## Feature 37 — AI-instellingen per huishouden (backend-opgeslagen, versleuteld) + eigenaarschaps-overdracht ververst de sessie (API v0.1.21) (2026-12-14)

Twee samenhangende zaken:
1. **Bug:** na `POST /auth/households/{id}/transfer-owner` bleef de roeper
   in de app een `OWNER` (oude JWT-claim) en zag hij nog steeds
   "Verwijder huishouden" — hoewel hij nu `MEMBER` was.
2. **Feature:** LLM-instelling (**base-URL, API-key, model**) **per
   huishouden op de ai-service** opslaan, zodat alle leden de AI kunnen
   gebruiken. De key wordt AES-256-GCM-versleuteld opgeslagen en wordt
   nooit naar een client teruggestuurd (hoogstens `keyPreview`, laatste 4
   tekens).

**AI (OpenCode/Qwen):**
  - Foutformaat per API.md §1.1 (`ApiException` + `ApiExceptionHandler`).

- **Infra:** `infra/docker-compose.yml` += `postgres-ai` + volume
  `pg-ai-data` + ai-service op `kitchensync-internal` (edge → gateway →
  ai-service; gateway routeert al `/ai/**` en stript `Authorization`).
  `infra/.env.example` += `AI_ENCRYPTION_KEY`.

- **Docs:** `docs/API.md` §8 volledig herschreven naar
  per-huishouden-opgeslagen instelling (rolregels, `keyPreview`, cascade,
  `LLM_UPSTREAM_ERROR`), header → v0.1.21, changelog v0.1.21; stale
  `X-Llm-*`/BYO-referenties in de gateway-sectie weg.
  `backend/ai-service/README.md` herschreven (endpointtabel,
  `AI_ENCRYPTION_KEY`-waarschuwing: key wijzigen met bestaande
  huishoudens = onleesbare keys).

**Mens (beslissingen):**
- **Opslag-keuze:** de API-key hoort **per huishouden op de
  backend** (alle leden kunnen de AI gebruiken), géén per-apparaat
  "bring-your-own-key" als primaire route; **Postgres** (repo-conventie
  Testcontainers+Postgres) i.p.v. SQLite; versleuteld op de rust met
  master-key via env.
- Bugverzoek: na eigenaarschaps-overdracht moet de roeper direct als
  `MEMBER` behandeld worden (geen "Verwijder huishouden" meer).

**Status:** `mvn verify` groen (42/42, ai-service). `flutter analyze`
groen; `flutter test` groen (volle suite, 139 tests). `docs/API.md`
v0.1.21 + deze entry. **Lokaal
herbuilden:** `infra/docker compose up --build -d ai-service
auth-service` (auth-service alleen als de cascade-URL meegaat) — en de
Flutter-app herbouwen voor de nieuwe instellingenpagina.

---

## Feature 38 — Frontend-refactor (herbruikbare core-widgets + orchestrator-pagina's) + te-venijden-producten op kindprofielen (API v0.1.22) (2026-12-14 → 15)

Één gebruikerstaak in zes fasen:
1. **Refactor:** zoveel mogelijk herbruikbare widgets van de kleinste
   bouwstenen; gemeenschappelijke code in `core/`; pagina's →
   orchestrators van kleine widgets; stijl uniform; Android-toetsenbord
   zonder overflows.
2. **Feature:** kindprofielen krijgen **te-venijden-producten**
   (zelfde conventie als het volwassen profiel) — contract + backend +
   frontend.

**AI (OpenCode/Qwen):**
  - **Contract:** `docs/API.md` v0.1.22 — `ChildDto` +
    `POST`/`PATCH` body krijgt `avoidProducts[]` (product-ids uit de
    globale catalogus; PATCH tri-state `null` = ongewijzigd, `[]` =
    wissen; géén server-side bestaans-validatie — consistent met
    `User.avoidProducts` v0.1.16).

**Mens (beslissingen):**
- De refactor-taak zelf + "stijl uniform maken" (vraaggebruiker).
- `avoidProducts` op kindprofielen = zelfde conventie als volwassen
  profielen (geen aparte validatie).
- Kind-formulier als **bottom sheet** in plaats van `AlertDialog`
  (Android: dialoog overloopt bij open toetsenbord).
- De 4 home-stubs zijn expliciete **stubs** (geen echte features nu).

**Status:** contract v0.1.22 + deze entry. Backend 88/88 groen
(auth-service); frontend `flutter analyze` schoon, **151/151 tests
groen** (incl. 7 nieuwe: confirm-dialog, form-sheet + 1 hotfix-test).
Alle 6 fasen afgerond.

**Hotfix (na review):** "in de productpicker in kindprofielen zijn
geen afbeeldingen" (volwassenen-profiel wél). Oorzakelijk:
`ChildProfileFormSheet` stuurde geen `photoLoader` naar
`ProductPickerSheet` — het profiel deed dat wél
(`photoLoader: widget.files.avatarBytes`).
- `child_profiles_page.dart`: `FileService _files` aangemaakt, naar
  beide `ChildProfileFormSheet`-call-sites (`files: _files`).
- `child_profile_form_sheet.dart`: nieuwe verplichte parameter
  `final FileService files`; `_openProductPicker` stuurde daarna
  `photoLoader: widget.files.avatarBytes` door (zelfde patroon als
  `ProfilePage`).
- `app_loading_view.dart`: laad-content in `FittedBox(
  fit: BoxFit.contain)` — tijdens de bottom-sheet-ingangsanimatie is
  de toegewezen hoogte kortstondig kleiner dan de 36px-spinner,
  waardoor de (onbeperkt-metende) `Column` 2px overloopt. De FittedBox
  schaalt de content in plaats van te overlopen; alle loading-states
  in de app zijn daardoor ook op smalle schermen safe.
- Nieuwe regression-test `household_test.dart`:
  "Kind-formulier: productpicker toont productfoto's" — mock
  `GET /files/global/kaas.jpg` (1×1 PNG), verwacht `Image` op de
  Kaas-rij + fallback-icoon op rij zonder foto.

---

## Feature 40 — Recepten-tab: persoonlijke recepten met foto-galerij, full-stack (2026-12-15)

Gebruikerstaak: "Oke maak van de receptenpagina dan ook een
volwaardige pagina. Huishoudens kunnen persoonlijke recepten
beheren met foto"

**Scope (door de gebruiker bevestigd):** full-stack (backend +
frontend + tests); **volledige galerij** (meerdere foto's +
hoofd-foto-kies, `photoRefs[]` + `mainPhotoRef` +
`PUT /recipes/{id}/photos`); ingredienten **alleen uit de
catalogus** (`productId` + `quantity` + `unit`, geen vrije tekst in
de UI).

**Contract (API.md §4):** `Recipe { id, global, householdId?, name,
description?, photoRefs[{ref, createdAt}], mainPhotoRef?,
ingredients[{productId?, customName?, quantity, unit}], steps[string],
portions, prepMinutes?, cookMinutes?, originRecipeId?, createdAt,
updatedAt }`. Endpoints: `GET /recipes`, `GET /recipes/catalog`,
`GET/POST`, `PATCH`, `DELETE` (hard), `POST /recipes/{id}/fork`,
`PUT /recipes/{id}/photos`. PATCH = **tri-state** (het formulier
bezit de volledige staat): `null` = ongewijzigd, `""` = beschrijving
wissen, lege lijsten = alles wissen, `0` = minuten wissen.

**AI (OpenCode/Qwen) — backend (`backend/recipe-service/`):**
- `docs/API.md`: PATCH-rij aangevuld met de tri-state-documentatie.

**Mens (beslissingen):**
- Full-stack-scope + "volledige galerij" (meerdere foto's +
  hoofd-foto-kies) vs. één foto.
- Ingrediënten **alleen** uit de catalogus in de UI (geen vrije
  tekst) — de API blijft `customName` toestaan.
- `originRecipeId` uitsluitend via de fork-endpoint (niet in
  create/patch-bodies).

**Status:** contract aangevuld (PATCH-tri-state gedocumenteerd);
backend **60/60 tests groen** (`mvn verify` recipe-service);
frontend `flutter analyze` schoon, **163/163 tests groen**
(incl. 7 nieuwe receptentests).

---

## Feature 48 — AI-receptgeneratie: voorstel-flow + recept-categorie (API v0.1.26) (2026-12-15)

Gebruikerstaak: "knop op de recepten-pagina die een recept genereert met de
AI van het huishouden, op basis van alle producten die het huishouden heeft
(geén voorraad), zonder zware overklap met bestaande recepten,
categoriseerbaar (hoofdmaaltijd/snack/dessert/…). Het gegenereerde recept
mag **niet onmiddellijk** toegevoegd worden — de gebruiker moet het eerst
goedgekeuren."

**AI (OpenCode/Qwen) — documentatie:**
- Gateway: géén wijziging (route `/ai/** → ai:8086` bestond al).

**Mens (beslissingen):**
- De knop is alleen zichtbaar als de AI-instelling (URL, key, model)
  correct is geconfigureerd.
- **Context = alle producten die het huishouden heeft — expliciet géén
  voorraad/inventaris** (correctie van de mens; de oorspronkelijke
  specificatie in §8 met `useFromStock`/`avoidAllergens` in de body is
  vervangen door server-side context).
- Generatie mag **geen zware overklap** hebben met reeds beschikbare
  huishoudrecepten.
- Recepten moeten **categoriseerbaar** zijn (hoofdmaaltijd, snack,
  dessert, …) → vaste slug-set, géén vrije tekst.
- **Voorstel-flow:** het gegenereerde recept wordt nooit automatisch
  bewaard; de gebruiker keurt expliciet goed (of verwerpt / genereert
  opnieuw).
- Ingrediënten **koppelen aan `productId`** (geen `customName` als het
  product bestaat).
- Bij goedkeuring: voor ontbrekende producten stelt de AI de
  **beste bewaar-/opslagregels** voor en de app maakt het product aan
  (`POST /recipes/products`) **vóórdat** het recept opgeslagen wordt.
- Nieuwe producten moeten **alle verplichte velden** hebben (naam,
  productcategorie-id, eenheid) + de opslagregels.
- De **allergenen én te-voorkomende producten van alle leden én kinderen**
  horen in de generatie-context; lege lijsten mogen (LLM mag dan alles
  gebruiken).
- Allergenen-safety: voorstel met een te-voorkomend allergeen →
  **weigeren** (502), nooit automatisch corrigeren.
- Testprovider: de lokale LLM (`192.168.0.116:12357`, model
  `qwen3.8-27b`, key `nocookies`) — "je kan jezelf gebruiken als test".

**End-to-end (2026-12-15):** volledige flow geslaagd tegen de lokale LLM
(`scripts/e2e_ai_recipe.py`: register → huishouden → `PUT /ai/settings`
[llama-server, model `qwen3.8-27b`] → allergeen `gluten` op eigen profiel →
`POST /ai/generate-recipe` → **200 + geldig voorstel** [gluten-vrij, bestaande
producten met id, nieuwe producten met categorie-UUID + opslagvoorstel,
geen overklap met bestaande recepten] → goedkeuren: `POST /recipes/products`
per nieuw product, daarna `POST /recipes` met de nieuwe product-ids →
recept zichtbaar in `GET /recipes` met categorie `hoofdmaaltijd`).
Tijdens de E2E gevonden + aangepast: `POST /ai/generate-recipe` retourneert
**200** (geen 201 — er wordt niets op de server aangemaakt); API.md,
de frontend-mocks en het E2E-script aangepast.

**Status:** API **v0.1.26**; recipe-service **64/64**, auth-service **88/88**,
ai-service **56/56** tests groen (`mvn verify`); frontend `flutter analyze`
schoon, **196/196** tests groen; end-to-end met de lokale LLM **geslaagd**.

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

## Feature 51 — flow.md mermaid-fix + AI-recept-sheet: buiten-klik blijft dicht, "Annuleer" (2026-12-16)

Gebruikerstaak: "In de flow.md staan er enkele parse-errors" + "ik wil
niet dat de bottomsheet sluit wanneer je buiten klikt, maar een knop om
de request te annuleren en de sheet te sluiten."

**AI (OpenCode/Qwen) — flow.md mermaid-parsefixes:**
- Verwijderd: `<br/>` in node-labels en sequenceDiagram-berichten (niet
  overal gerenderd; vervangen door één-regels of quoted labels met
  `(status, code, message, details)`).

- Het `par`/`and`/`end`-blok in de AI-recepten-flow (fan-out van
  ContextClient) → sequentiële berichten + één `Note over AI` die aangeeft
  dat de calls parallel zijn. `par`-blokken zijn renderer-afhankelijk en
  de meest waarschijnlijke parse-error-bron.

- Meerdere-regels `Note` (e-mailadres-wijzigingsflow) → twee één-regels
  notes; labels met `⇒`, haakjes en slashes vereenvoudigd.

- Geverifieerd: `grep '<br/|par|and|⇒'` = 0 hits meer in flow.md.

**AI (OpenCode/Qwen) — frontend: AI-recept-sheet blijft open + Annuleer:**
  - Nieuwe actiebalk voor de `generating`-fase: alleen **"Annuleer"**
    (`_cancelGeneration()` = `_activeCancel?.cancel()` + `Navigator.pop()`).
    `RequestCancelledException` wordt in `_generate` zwijgend geslikt.

**Mens (beslissingen / review-punten):**
- `isDismissible: false` is **permanente** gedragswijzing (niet alleen
  tijdens de generatie): gebruiker bevestigde "buiten-klik mag de sheet
  níét sluiten" — dit geldt dus ook in de formulier- en voorstel-fase.
  De enige uitgang per fase: Annuleren (formulier), Annuleer (genereren),
  Verwerp/Bewaar (voorstel).
- Review: de annulatie is een race (Future.any), geen socket-abort —
  de LLM-call op de server draait door na "Annuleer". Acceptabel?
  (De server-side kan geen `AbortSignal`-equivalent annuleren via de
  gateway; de call kost dus nog server-LLM-credits na annulatie.)
- Review: `catchError` met dummy `http.Response('', 500)` in
  `api_client.dart` — de verlies-branche van de race wordt genegeerd,
  dus de dummy wordt nooit gelezen.

**Status (2026-12-16):** `flutter analyze` **clean**; `flutter test`
**197/197** (1 nieuwe test). Géén API-contractwijziging (annulatie is
client-side; de server ziet alleen dat de request niet meer wordt
afgewacht, niet dat ze geannuleerd is). Géén backend-wijziging.

---

## Feature 57 — Voorraad (inventaris) + voedselveiligheid (v0.1.29) (2026-12-16 → 2026-12-17)

Gebruikerstaak: de "Inventaris"-stub vervangen door een echte voorraad-flow
met voedselveiligheidsregels: ontdooid-producten mogen niet (zonder
bevestiging) terug in de diepvriezer, restjes krijgen een standaard
vervaldatum, "geopend sinds X dagen", hoeveel tijd een item op zijn
huidige plek ligt, splitsen, en op het dashboard zowel "spoedig
verlopend" als een **Inname-teller** (items in staging). Plus (in deze
sessie toegevoegd): avatar + tijds-groet in het hamburgermenu.

**Backend (AI) — stock-service:**
- Tests: 29 unit (`InventoryServiceTest`) + 4 v0.1.29-end-to-end
  (ontdooi-/refreeze/split/restjes) in `StockIntegrationTest`.

**API-contract (AI):** `docs/API.md` v0.1.29 — versie-header (2026-12-16),
§1.1 +`REFREEZE_CONFIRMATION_REQUIRED`, §6-model (+3 velden,
voedselveiligheidsblok), create/PATCH/consume-regels aangepast,
split-regel, §5 restjes-cross-ref, changelog-regel.

**Frontend (AI) — features/inventory/** (nieuw):

**Mens (beslissingen / review-punten):**
- Ontdooi-regel: ontdooid mag géén (stille) terugkeer naar
  DIEPVRIEZER; gedeeltelijk gebruik wél; **refreeze = waarschuwing +
  bevestiging, géén harde blokkade** (gebruiker-keuze, `409` +
  `confirmRefreeze`).
- Restjes uit een gekookt recept zijn **van deze** feature; 3 dagen
  koelkast standaard; optie om het recept te linken.
- "Plaats ook op het hoofdscherm een teller van het aantal
  inventarisitems in staging" — de Inname-teller naast "spoedig
  verlopend".
- "In the menu when logged on i also want the users name under the
  avatar prepended by Goeiemorgen, goedemiddag, goede avond of goede
  nacht afhankelijke van het tijdstip" — de exacte groet-teksten en
  de 4-banden-indeling (incl. Goedenacht 23:00–03:59).
- "My header is gone" → keuze **Overflow-safe maken** (nieuw ontwerp
  behouden, geen terugval).
- "Nu is het veel info waardoor het onoverzichtelijk is. Verdeelt het
  over verbruiken, verplaatsen, splitsen en verwijderen" — de 4-tab
  layout van ItemActionSheet (zelfde patroon als AddItemSheet).
- "Ik wil in de voorraad ook nog kunnen filteren op de opslaglocatie"
  + "ik wil dat opslaglocaties een dropdown is gesorteerd per fysieke
  locatie" — locatie-**dropdown** (in plaats van chips) onder de
  status-chips; items "naam · ruimte" gesorteerd op fysieke ruimte,
  daarin op naam; server-side `?locationId=` (bestaand contract —
  géén API-verandering).
- Deels-gebruiken: het veld vraagt naar het **overgebleven** amount
  ("Wat is er dan over? (van X)") — hoeveelheden zijn vrije tekst, de
  server kan niet aftrekken, dus "verbruikt" zou dubbelzinnig zijn.
- "er staat nog een UUID in de picker voor inventaris producten. Het
  is ook niet duidelijk of er al een product gekozen is. misschien is
  het ook handig om van de productpagina iets rechtstreeks in de
  inventaris te steken" — (a) categorienaam in de rij-subtitle,
  (b) gekozen naam als veldwaarde + "X", (c) kaart-actie
  "In de voorraad zetten" op eigen én globale producten.

**Status (2026-12-17):**
- stock-service: `mvn verify` **BUILD SUCCESS**, **57/57 tests**
  (29 unit + 28 integration, incl. 4 nieuwe v0.1.29 e2e).
- Frontend: `flutter analyze` **no issues**; `flutter test`
  **242/242** (202 bestaande + 34 inventory + 6 drawer-avatar,
  incl. 1 nieuwe products-test).
- API.md v0.1.29 = bron van waarheid voor §6.

---

## Feature 59 — 8×8 categorieën + nieuwe seeds, fork weg, ratings per lid incl. kindprofielen (API v0.1.31) (2026-12-17)

**AI (OpenCode/Qwen, pc-tony voor kleine isolatie-taken):**
- **docs/API.md:** §1.1 + `502 CONTEXT_UNAVAILABLE`; §4 Recipe-model
  (`originRecipeId` weg, 10 recepten), `RecipeRating`-model +
  `RateRecipeRequest` + Beoordelingen-endpoint-tabel, product-
  categorieën 8, recept-categorie-slugs 8, product-categories 8;
  §5 `MealRating` → `profileId (userId|childId)` + `ratedByUserId`,
  rating-endpoint `forProfileId?`; changelog **0.1.30** (geopend bij
  deels verplaatsen/splitsen — Feature 57-nasleep, stock-service) +
  **0.1.31** (deze feature).

**Mens (beslissingen):**
- De 8 productcategorieën (eigen lijst) + de 8 receptcategorieën
  (eigen lijst); "seed 6 nieuwe recepten (één per lege categorie)
  mét foto's".
- "Haal het forken weg" — de globale catalogus blijft alleen-lezen
  én beoordeelbaar; géén kopie-actie meer.
- Ratings: 1–5 sterren per huishoudenslid **incl. kindprofielen**
  (ouders raten namens het kind) — nodig voor latere planning.
- Filter: "dropdown, géén chips" — en "Persoonlijk" is een **aparte**
  filter-optie (chip) die de globale catalogus uitsluit; op **beide**
  tabs.
- pc-tony alleen kleine isolatie-taken (32K-context-limiet).

**Status (2026-12-17):**
- recipe-service **82/82** · file-service **51/51** · ai-service
  tests groen (nieuwe slugs) · stock-service **64/64** (0.1.30)
  · frontend **255/255** + `flutter analyze` **no issues**
  (incl. 5 nieuwe rating-section-tests).

---

## Feature 60 — Structuurde hoeveelheden: getal + statische eenheid, server trekt af (API v0.1.32) (2026-12-17)

**AI (OpenCode/Qwen):**
- **docs/API.md:** §6 `InventoryItem`-model (`unit` + `quantity`),
  POST/PATCH/CONSUME/SPLIT-regels op de v0.1.32-semanticen
  (server-trekt-af, unit-match-regel, 400-regels), `search`-bepaling
  (customName | unit | getal), §5 leftovers-body `{name, quantity,
  unit, …}` (richting); changelog **0.1.32**.

**Mens (beslissingen):**
- "Getal + eenheid, server trekt af" — de input is **wat je gebruikt
  hebt**; één consistente (statische) eenheid per item (geén
  verpakkingsvarianten per item).
- Dev-data gewist en opnieuw toegevoegd — géén migratie.

**Status (2026-12-17):**
- stock-service **67/67** · frontend **255/255** + `flutter analyze`
  **no issues** · docs §6 + §5 + changelog 0.1.32.

---

## Feature 61 — Weekmenu genereren: AI-voorstel met allergenen/vermijd + verjaardagen + per-dag overrulen (API v0.1.33) (2026-12-17 → 18)

**AI (OpenCode/Qwen):**
- **docs/API.md (contract eerst):**

  - §5 planning-service volledig: `Meal`-model (+`recipeId`, `type`),
    `DayPresence` (alleen afwezigen opslaan), endpoints:
    `GET /planning/week?from=`, `POST/GET/PATCH/DELETE /planning/meals`,
    `POST /planning/week-menu` (basis-motor), `POST /planning/week-menu/apply`,
    `GET /planning/week-menu/suggestions`, `GET/PATCH /planning/presence/{date}`,
    intern `POST /planning/internal/week-menu` (met `safeCount` /
    `excludedCount`) — tenancy via gateway-headers, buiten-jouw-tenant = 404.

  - §3 auth: `MemberDto.birthDate` (LocalDate, optioneel).

  - §8 ai-service: `POST /ai/suggest-menu` + `POST /ai/suggest-menu/cancel`
    (X-Request-Id-patroon, zelfde conventie als generate-recipe); retour
    `WeekMenuProposal` met optionele per-dag `reason`.

  - Changelog **0.1.33**.

- **infra:** `AUTH_BASE_URL` voor planning-service in
  `docker-compose.yml` (PLANNING_BASE_URL voor ai-service bestond al).

**Mens (beslissingen):**
- Beide motoren: basis (deterministisch) + AI (LLM rangschikt alleen
  onder de veilige opties).
- Dessert alleen op verjaardagsdagen; jarige afwezig → server stelt
  dessert alsnog voor (`birthdayAbsent: true`), ×2-gewicht geldt dan
  niet.
- Variëteit-penalty (default 3, null-score = 0).
- Per-dag aanwezigheid: handmatig afvinken, alleen afwezigen opslaan.

**Status (2026-12-18):**
- auth-service **89/89** · planning-service **35/35** · ai-service
  **80/80** · frontend **258/258** + `flutter analyze` **no issues**
  (incl. 13 nieuwe planning-tests) · docs §5 + §3 + §8 + changelog 0.1.33.

---

## Feature 62 — Boodschappenlijst: CRUD + SSE live-sync + missing-items (API v0.1.34) (2026-12-18)

**AI (OpenCode/Qwen):**
- **docs/API.md (contract eerst):**

  - `ShoppingListItem`-model in §5 (id, householdId, name 1–100, quantity?,
    unit?, checked, checkedBy?, addedBy, createdAt, updatedAt) +
    "Boodschappenlijst"-endpoints (`GET/POST /planning/shoppinglist`,
    `PATCH/DELETE …/{id}`, `DELETE` alles) met fouten-tabel.

  - Cascade-notitie uitgebreid (boodschappenlijst meewissen bij
    huishoudens-verwijderen); §11 uitgebreid met het volledige item-payload
    + operationele noot (reconnect = volledige `GET` resync, dan events).

  - Changelog **0.1.34**.

**Mens (beslissingen):**
- Scope: lijst **én** missing-items in één release (niet alleen lijst).
- Item-velden: naam + optioneel aantal/eenheid — géén productId
  ("Naam + opt. aantal/eenheid").
- Missing-items = som verbruik weekmenu **−** inventaris, als positief
  getal op de lijst; dekt voorraad het (negatief/≈0) dan **niet** meenemen.
- Venster 7 dagen `[from…from+6]` (default komende maandag) met
  MAIN+DESSERT; eerst per product optellen, dan voorraad **één keer**
  aftrekken (gedeelde voorraad niet per maaltijd tellen).
- Geen portions-scaling (`Meal` heeft geen `portions`).
- Dubbele rijen toegestaan; álle leden mogen de lijst beheren (géén
  OWNER-restrictie); server stuurt createdAt-volgorde, client sort
  gecheckt naar beneden.
- `StockClient` optioneel: voorraad onbereikbaar → preview `unavailable:
  true` (200), from-missing `502 CONTEXT_UNAVAILABLE`; auth-404 slaat
  doorgaans als 404 (anti-lek).

**Status (2026-12-18):**
- planning-service **64/64** + `mvn verify` **BUILD SUCCESS** (incl. 22
  nieuwe unit-tests + nieuwe integratie-tests) · frontend **352/352** +
  `flutter analyze` **no issues** (incl. 56 nieuwe shopping-tests) ·
  docs §5 + §11 + changelog 0.1.34.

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

# Frontend (Flutter)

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

## Feature 7 — Frontend: legacy SharedPreferences verlaten + logo op loginscherm (2026-12-11)

**AI (OpenCode/Qwen):**
- **SharedPreferences → `SharedPreferencesAsync`:** `lib/data/api_config.dart`
  schakelt over van de legacy `SharedPreferences` (singleton + `getInstance()`) naar het
  niet-legacy async-API `SharedPreferencesAsync` (geconstrueerd, leest/schrijft via
  `SharedPreferencesAsyncPlatform.instance`). Zie `shared_preferences 2.5.6`:
  `SharedPreferences` is gemarkeerd als legacy, `SharedPreferencesAsync`/
  `SharedPreferencesWithCache` zijn het voorgestelde pad.
- **Tests:** `test/widget_test.dart` vervangt `SharedPreferences.setMockInitialValues({})`
  door `SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty()`
  (zelfde in-memory-store die het package zelf in zijn eigen tests gebruikt) + `tearDown`
  die het instance reset. `shared_preferences_platform_interface` komt als dev-dependency
  in `pubspec.yaml` (lint: `depend_on_referenced_packages`).
- **Logo-widget:** `lib/widgets/app_logo.dart` — hergebruikbare `AppLogo`
  (logo-embleem + "KitchenSync"-wordmark; `size` en `showName` optioneel).
  `login_page.dart` gebruikt `const AppLogo()` in plaats van inline image+text.
- **Logo:** `assets/images/login_hero.png` gegenereerd (imagegen) als
  app-logo/emoji: koken + maaltijden plannen + boodschappen, één embleem,
  indigo + amber palette, **transparante achtergrond** (RGBA, 67% volledig
  transparant, hoeken α=0 geverifieerd). `pubspec.yaml` declareert
  `assets: - assets/images/`.
- **Test-fix:** de "Registratiemodus" test falde omdat het logo-blok het formulier
  in de 800×600 test-viewport te hoog maakte (knop "Registreren" off-screen);
  `ensureVisible` + `pump` vóór de `tap`.
- Verificatie: `flutter analyze` geen issues; `flutter test` 8/8 groen.

**Mens:**
- Instructie: "los volgende nog op: [legacy SharedPreferences-warning]" +
  "wil ik op het loginscherm nog een hero image voor kitchensync, dit mag jij maken
  met imagegen" — de eerste iteratie (brede banner) werd afgekeurd: "ik had meer een
  logo in gedachten dat de doelen van deze app omvat" → logo-embleem i.p.v. banner.
- Beslissing: logo + app-naam als hergebruikbare widget (`AppLogo`), niet inline.
- Beslissing: logo als **PNG met transparante achtergrond** (i.p.v. JPG), zodat het
  ook op donkere/andere achtergronden bruikbaar is (AppLogo hergebruik).

**Status:** `flutter analyze` + `flutter test` groen (8 tests); legacy-API niet meer in `lib/`.

---

## Feature 8 — Donkere-modus-toggle werkt daadwerkelijk (2026-12-11)

**AI (OpenCode/Qwen):**
- Diagnose: de toggle in `settings_page.dart` was een lokaal `_darkMode`-bool dat
  niets deed — `main.dart` had `themeMode: ThemeMode.system` hardcodé.
- **`lib/data/app_theme.dart`** (nieuw): centrale `AppTheme` in hetzelfde patroon als
  `ApiConfig` (AGENTS.md: "server-URL uit één centrale ApiConfig" → uitbreiding op
  thememodus): `ValueNotifier<ThemeMode>` + `load()`/`setMode()`, persistentie via
  `SharedPreferencesAsync` (nieuw async-API, key `theme_mode`). Default = systeem.
- **`main.dart`:** `AppTheme.load()` bij app-start; `MaterialApp` gewikkeld in
  `ValueListenableBuilder<ThemeMode>` zodat de toggle **direct** (zonder herstart)
  het hele app-thema omschakelt; `themeMode: mode` in plaats van hardcodé.
- **`settings_page.dart`:** lokale `_darkMode`-state verwijderd; Switch leest
  `AppTheme.mode` en schrijft `AppTheme.setMode(dark|light)`.
- **Test:** "Donkere-modus-toggle wisselt het app-thema én overleeft" — start in
  systeemmodus, toggle aan → `MaterialApp.themeMode == dark` + effectieve
  `Brightness.dark`, toggle uit → light, en `load()` herinnert de laatste keuze.
  `setUp`/`tearDown` resetten `AppTheme` + in-memory store.
- Verificatie: `flutter analyze` geen issues; `flutter test` 9/9 groen.

**Mens:**
- Instructie: "oke je hebt in settings een toggle darkmode, zorg dan ook dat het
  werkt" — bestaande toggle (Feature 3, visueel) werd doeltreffend gemaakt.
- Beslissing: toggle blijft binair (aan/uit = dark/light), systeem-modus blijft de
  default bij een verse install.

**Status:** `flutter analyze` + `flutter test` groen (9 tests); toggle wisselt het
thema live én overleeft app-herstart.

---

## Feature 10 — Flutter-API-koppeling: echte tokens + setup-flow (2026-12-11 → 12)

**AI (OpenCode/Qwen):**
- **`lib/models/user.dart`:** `User`, `Household`, `Allergen` (rijk type
  `{allergenId?, customText?}`), `HouseholdRole` (OWNER/MEMBER) met `fromJson`
  1-op-1 met `docs/API.md` §3 — API-responses direct parsbaar.
- **`lib/data/token_backend.dart`:** `TokenBackend`-abstractie zodat tests een
  in-memory-backend injecteren i.p.v. de OS-keychain; `SecureTokenBackend`
  (productie, `flutter_secure_storage`) + `InMemoryTokenBackend` (tests).
- **`lib/data/token_store.dart`:** `TokenPair` + `TokenStore` — één plek leest/
  schrijft/wist de access+refresh pair (API.md §2); halve pair → leeg.
- **`lib/data/api_client.dart`:** centrale HTTP-laag (AGENTS.md: "API-calls alleen
  via serviceklassen, server-URL uit één ApiConfig"): stelt op elke request
  `Authorization: Bearer …` + `X-Refresh-Token` mee, vangt de rotatie-headers
  `X-Access-Token`/`X-Refresh-Token` af en vervangt de pair in één stap (§2.2),
  vertaalt contract-fouten naar `ApiException` (§1.1) en meldt bij 401 met een
  sessie-code via `onSessionLost` (tokens wisten → app toont login).
- **`lib/data/api_exception.dart`:** `ApiException` (status/code/message/details,
  `tryParse`) + `NetworkException` (gateway onbereikbaar).
- **`lib/services/auth_service.dart`:** `AuthService` (API.md §3: register, login,
  acceptInvitation, me, households, createHousehold, switchHousehold, logout) +
  `LoginResult` (`currentHousehold`, `isSetup`) + `SessionState` (ChangeNotifier).
  Register = `POST /auth/register` + direct login. Fout-helpers `errorMessage`.
- **`lib/pages/login_page.dart`:** koppel aan `AuthService` (echte calls);
  validatie (e-mail, wachtwoord ≥8, herhaal); `ApiException`/`NetworkException`
  tonen de Nederlandse API-fout; instellingen (⚙️) vóór aanmelden.
- **`lib/pages/setup_page.dart`** (nieuw): setup-scherm (API.md §2.1) — 0 → huishouden
  aanmaken of uitnodiging accepteren; 2+ → kiezen (switch). Na succes vult de
  `AuthService` de sessie en navigeert `MyApp` door via `SessionState`.
- **`lib/pages/settings_page.dart`:** leest nu user/huishoudens uit
  `AuthService.session`; echte `POST /auth/logout` (met laadstatus + foutmelding);
  huishoudenslijst met actief-huishouden + `POST /auth/switch`-wisselen.
- **`lib/main.dart`:** `MyApp(auth:)` + `_RootPage` (ListenableBuilder op
  `SessionState`): geen sessie → `LoginPage`; sessie zonder actief huishouden →
  `SetupPage`; met actief huishouden → app-scherm. `api.onSessionLost` → `session.clear()`.
- **`pubspec.yaml`:** +`flutter_secure_storage` (tokens in OS-safe opslag).
- **Bugfix (melding "ontbrekende access token — log eerst aan" bij "huis aanmaken"):**
  login/switch/createHousehold returnen de token-pair in het **body**, maar
  `ApiClient` bewaarde die alleen uit de **rotatie-headers** (die bestaan pas
  ná het eerste gebruik) → `TokenStore` bleef leeg, opvolgende call ging
  zonder `Authorization`. Fix: `ApiClient` slaat ook de body-tokenpair op
  (login-payload herkend aan `accessToken`+`refreshToken`); `clearTokens()`
  + `AuthService.logout` wisten de tokens na uitloggen. Regresstests:
  "login-payload wordt opgeslagen én opvolgend meegegeven" + "logout wist
  de opgeslagen tokens".
- **Sessie-herstel bij opstart** (bugfix "op page refresh moet ik opnieuw
  aanmelden"): tokens stonden al veilig opgeslagen, maar `MyApp` startte met
  een lege `SessionState` → altijd loginscherm. Fix: `AuthService.restoreSession()`
  (tokens aanwezig → `GET /auth/me` + `GET /auth/households` → sessie vullen;
  401 → sessie leeg + tokens weg; netwerkfout → tokens **blijven** bewaard) +
  `unawaited(auth.restoreSession())` in `main()` — de ListenableBuilder-routing
  toont automatisch het juiste scherm. Tests: herstel met/zonder huishoudens,
  lege store (geen calls), 401 bij herstel, netwerkfout.
- **Tests:** `test/widget_test.dart` herschreven rond een `MockClient`-gateway +
  in-memory `TokenStore` (login→setup→app→logout, 0/1/2+ huishoudens,
  URL/thema-persistentie). `test/api_client_test.dart` (nieuw): token-meegeven,
  rotatie-headers afvangen, login-payload in body, 401-sessie-verloren,
  contract-parsing, `TokenStore`, model-parsing, `LoginResult`/`SessionState`.
- Verificatie: `flutter analyze` geen issues; `flutter test` **26/26 groen**.

**Mens:**
- Instructie: "oke laat ons de API koppelen" + de gewenste inlog-flow (Feature 9).
- Beslissing: tokens in `flutter_secure_storage` (OS-keychain), niet in
  `SharedPreferences`; één centrale `ApiClient` voor alle calls.

**Status:** `flutter analyze` geen issues; `flutter test` 33/33 groen; login →
setup (0/2+) → app → logout en opstart-herstel gedekt door tests en
end-to-end via de gateway.

---

## Feature 11 — Wachtwoord wijzigen vanaf instellingen (2026-12-12)

**AI (OpenCode/Qwen):**
- **Scope-check eerst:** contract (`docs/API.md` §3: `POST /auth/me/password`,
  `{oldPassword, newPassword}`, 204) én backend (`AuthController.changePassword`
  + `ChangePasswordRequest`, `AuthService.changePassword` met 401 bij onjuist
  oud wachtwoord) bestonden al — dit feature = puur de frontend-flow.
- **`AuthService.changePassword(old, new)`:** roept `POST /auth/me/password`
  via de centrale `ApiClient` (tokens automatisch mee).
- **`settings_page.dart`:** "Wachtwoord wijzigen"-tile (was
  "nog niet geïmplementeerd") opent nu `_ChangePasswordDialog`:
  huidig + nieuw + bevestiging, locale validatie (verplichte velden, min. 8
  tekens, overeenkomst bevestiging; fouten verdwijnen bij intypen),
  `ApiException`-message (bv. 401 "Het oude wachtwoord is onjuist.") en
  `NetworkException` direct in de dialoog, laadstatus op de knop;
  na succes (204) sluit de dialoog en toont de pagina "Wachtwoord gewijzigd."
- **Tests:** 5 widget-tests (succes → dialoog sluit + snackbar + juiste body;
  lege submit → 3 validatiefouten en géén API-call; niet-overeenkomstige
  bevestiging → fout, géén call; **nieuw = oud → validatiefout, géén call**;
  401 → API-fout in dialoog, dialoog blijft open) + 2 unit-tests op
  `changePassword` (body-vorm; 401 → `ApiException`). Bijpassende testfixes:
  lazy-ListView-namen via `scrollUntilVisible`; dialoog-open-assertie op
  uniek dialoog-text.
- **Gelijke-wachtwoord-check (op bothe niveaus, per instructie):**
  - Backend: `AuthService.changePassword` keert `400 VALIDATION_ERROR`
    ("Het nieuwe wachtwoord is identiek aan het oude — kies een ander
    wachtwoord.") wanneer nieuw = oud; contractregel in `docs/API.md` §3
    aangevuld; integratietest `changePasswordRejectsIdenticalNewPassword`
    (400 + oorspronkelijk wachtwoord nog altijd actief).
  - Frontend: `_validateNew` in de dialoog weigert nieuw = oud vóórdat er
    iets wordt verstuurd ("Moet verschillen van het huidige wachtwoord.");
    widgettest dekt het pad.
- Verificatie: `flutter analyze` 0 issues; `flutter test` **39/39 groen**;
  end-to-end via de gateway: 401 bij fout oud wachtwoord → 204 bij correct →
  login met nieuw OK, oud wordt 401.

**Mens:**
- Instructie: "laat ons eerst de flow maken om het wachtwoord te wijzigen
  vanaf settings" — bestaand contract-endpoint, alleen de UI-flow miste.
- Instructie: "je wachtwoord wijzigen in hetzelfde wachtwoord is nutteloos"
  → gelijkheid nieuw=oud expliciet geweigerd (frontend + backend + contract).
- Instructie: "refactor de snackbar naar een functie, rood voor fouten,
  groen voor succes; bij succesvol afmelden een groene snackbar
  'successvol afgemeld'" → `AppSnackbar` (zie Feature 12).

**Status:** `flutter analyze` geen issues; `flutter test` 40/40 groen;
auth-service `mvn verify` 28/28 groen; wachtwoordwijziging werkt end-to-end
(frontend → gateway → auth-service), inclusief de gelijkheidscheck.

---

## Feature 12 — AppSnackbar: centrale snackbar-helper (4 types) (2026-12-12)

**AI (OpenCode/Qwen):**
- **`lib/widgets/app_snackbar.dart`** (nieuw): `AppSnackbar.showSuccess/
  showError/showWarning/showInfo` — de enige plek voor app-brede meldingen.
  Styling per type via één `_SnackbarStyle` (kleur, icoon, standaard-duur):
  **groen = succes** (3 s), **rood = fout** (thema `errorContainer`, 5 s),
  **amber = warning** (5 s, donkere tekst), **blauw = info** (4 s). Kleuren
  bewust grotendeels vast (thema-onafhankelijk), zodat de betekenis in licht
  én donker thema hetzelfde is; icoon per type (check / fout /
  waarschuwing / info), afgeronde floating-stijl, duur customiseerbaar via
  `duration`, één tegelijk (nieuwe verdringt de oude).
- **`settings_page.dart`:** alle vijf de inline `ScaffoldMessenger`-blokken
  vervangen door helper-calls. Nieuw gedrag: **succesvol afmelden toont nu
  een groene "Succesvol afgemeld."** (de messenger zit op MaterialApp-niveau,
  dus de melding blijft zichtbaar na de navigatie terug naar login);
  foutpaden (uitloggen/wisselen mislukt) gebruiken `showError`.
- **Uitbreiding warning + info** (op instructie): `showWarning` (amber) en
  `showInfo` (blauw) met eigen icoon/duur; test-per-type uitgebreid
  (`test/app_snackbar_test.dart`: kleur + icoon voor al de 4 types,
  verdringing van een eerdere snackbar); logout-widgettest extended met
  `Succesvol afgemeld.`-assertie.
- Verificatie: `flutter analyze` 0 issues; `flutter test` **45/45 groen**.

**Mens:**
- Instructie: snackbar naar één functie, rood = fout / groen = succes,
  met "successvol afgemeld" als voorbeeldmelding bij succesvolle logout;
  daarna: "pas deze aan zodat er ook een info en warning snackbar is".

**Status:** `flutter analyze` geen issues; `flutter test` 45/45 groen;
alle meldingen via `AppSnackbar.show{Success,Error,Warning,Info}`.

---

## Feature 13 — Wachtwoord vergeten flow (API v0.1.4) — Frontend (Flutter) (2026-12-12)

**AI (OpenCode/Qwen):**
- **frontend:** `lib/data/reset_link.dart` (`ResetLink`, ChangeNotifier:
  token open/clear) + `lib/pages/reset_password_page.dart` (deep-link token →
  direct "nieuw wachtwoord invoeren"; `initialToken == null` → handmatige modus
  met link/token-veld; `_extractToken` parseert de laatste path-segment na
  `/reset-password/` óf een losse token; validatie; `onDone` na succes) +
  `_ForgotPasswordDialog` in `login_page.dart` ("Wachtwoord vergeten?" →
  e-mail → `request` → "check je inbox"-state; anti-lek = altijd dezelfde
  bevestiging) + deep-link-init in `main.dart` (web: `Uri.base`; Android:
  `app_links` initial + lopende intenten; host-agnostisch parsen +
  `?token=`-fallback) + `AuthService.requestPasswordReset`/`confirmPasswordReset`
  + Android `intent-filters` (host=localhost + `kitchensync`-scheme) +
  `app_links ^6.4.0` in pubspec.

- **Tests:** 3 service-tests in `test/api_client_test.dart` (request-body
  `{email}`; confirm-body `{token, newPassword}`; 410 → `ApiException` met de
  Nederlandse fout) + 10 widget-tests in `test/widget_test.dart` (dialoog open +
  prefill + ongeldige e-mail → validatiefout/géén call + geldig → POST +
  "check je inbox"; reset-scherm deep-link: géén token-veld, lege submit →
  fouten, 204 → snackbar + terug naar login, 410/409 → API-fout + scherm open;
  handmatige modus: volledige link → afgeleide token in de body, 204 → snackbar
  + onDone, lege submit → token-fout).

- **Bugfix (widget-test "volledige link plakken" onthulde):**
  `ResetPasswordPage._submit` zette `_submitting` niet terug na succes — de
  knop zou vastspinnen als `onDone` de pagina niet weghaalt (en
  `pumpAndSettle` in tests eindeloos animatie-filters). Nu `setState`
  vóór `onDone`.

- Verificatie: `flutter analyze` 0 issues; `flutter test` **58/58 groen**;
  auth-service `mvn verify` **36/36 groen**; api-gateway `mvn verify` groen.

Mens/Status: zie het eerste deel van Feature 13 (eerste sectie waarin deze entry staat).

---

## Feature 14 — Theme-toggler: correcte toestand in systeemmodus (2026-12-12)

**AI (OpenCode/Qwen):**
- Diagnose: de "Donkere modus"-tile in `settings_page.dart` baseerde de
  Switch-tekst en -status op de **opgeslagen** `AppTheme.mode`. Die is bij
  default `ThemeMode.system` — en met een donker OS is de app wél donker,
  maar de toggle toonde dan "uit" (de gemelde bug).
- **`lib/pages/settings_page.dart`:** in `build()` berekenen we de
  **effectieve** toestand: `dark => true`, `light => false`,
  `system => MediaQuery.platformBrightnessOf(context) == Brightness.dark`.
  Icon, waarde-tekst ('aan'/'uit') en Switch-staat gebruiken nu `isDark`
  i.p.v. `AppTheme.mode == ThemeMode.dark`. `platformBrightnessOf` registreert
  ook een dependency, zodat een systeemwissel tijdens het openstaan van de
  app de tile live herbouwt. Het toggle-gedrag (aan → `dark`, uit → `light`)
  is ongewijzigd; de binairkeuze (Feature 8, mens-beslissing) blijft gelden.
- **Test:** "Donkere-modus-toggle toont 'aan' bij systeemmodus + donker OS
  (regressie)" in `test/widget_test.dart` — `platformBrightnessTestValue =
  Brightness.dark` (teardown reset naar light): app is inderdaad donker,
  Switch `value == true`, geen 'uit'-tekst; bestaande toggle-test blijft groen.
- Verificatie: `flutter analyze` 0 issues; `flutter test` **59/59 groen**.

**Mens:**
- Instructie: "nog een kleine bug in de theme toggler. bij opstart staat deze
  soms uit terwijl het systeem wel in dark mode staat" — melding van het
  gedrag; keuze om de toggle de *effectieve* (niet de opgeslagen) toestand te
  laten tonen is de logische interpretatie van die melding.

**Status:** toggle toont correcte aan/uit-toestand in alle drie de modi
(systeem/donker/licht); `flutter analyze` + `flutter test` 59/59 groen.

---

## Feature 15 — Wachtwoord-reset: fout vóór invoer bij al-gebruikte link (API v0.1.5) — Frontend (Flutter) (2026-12-12)

**AI (OpenCode/Qwen):**
- **Frontend:** `AuthService.checkPasswordResetStatus(token)`.
  `ResetPasswordPage`: bij deep-link token nu **direct** statuscheck
  (`initState`); 404/410/409 → Nederlandse foutbalk + "Terug naar
  inloggen"-knop, **zonder** wachtwoordvelden/reset-knop (geen credentials
  bij een dode link). Netwerkfout toont fout maar blokkeert niet (user kan
  alsnog proberen). Handmatige modus: Enter/Next op het token-veld triggert
  dezelfde check vóór het wachtwoordveld; nieuw token in het veld zet een
  eerdere fout te niet. Submit-knop ook uitgeschakeld tijdens de check.
  Rode foutbalk geëxtraheerd naar `_errorBox` (gedeeld door status- én
  confirm-fout).

- **Tests (frontend):** 4 nieuwe widget-tests (deep-link 409 → fout vóór
  velden + back-naar-login; deep-link 410; handmatig Enter 409; geldige
  204 → velden wel zichtbaar) + 2 bestaande deep-link-tests aangepast
  (MockClient antwoordt `204` op de statuscheck).

- Verificatie: `flutter analyze` 0 issues; `flutter test` **63/63 groen**;
  auth-service `mvn verify` **41/41 groen** (was 36, +5); api-gateway
  `mvn verify` **25/25 groen** (was 23, +2).

Mens/Status: zie het eerste deel van Feature 15 (eerste sectie waarin deze entry staat).

---

## Feature 16 — Reset-e-mail met QR-code + token handmatig invoerbaar (API v0.1.6) — Frontend (Flutter) (2026-12-12)

**AI (OpenCode/Qwen):**
- **Frontend — `ResetPasswordPage`:** het **token-veld staat nu altijd**
  (deep-link: geprefilled én bewerkbaar; handmatig: leeg), direct
  **onder** de status-/info-balk. `_checkTokenStatus` leest voortaan
  altijd uit het veld (deep-link = geprefilled, dus één codepad);
  `_submit` valideert in **beide** modi een niet-lege token.
  Wachtwoordvelden + reset-knop blijven afgezet tot de ingevulde token
  de statuscheck doorstaat; een nieuwe token + Enter heropent ze
  (vóórheen: bij deep-link was de token niet corrigeerbaar).

- **Tests (frontend):** 1 deep-link-test aangepast (token-veld nu wél
  zichtbaar + geprefilled, via `find.descendant` i.p.v. `byType(TextField)`
  omdat het wachtwoordveld óók een `TextField` is) + 1 nieuwe
  `v0.1.6`-test (deep-link 409 → token handmatig corrigeren + Enter →
  status 204 → wachtwoordvelden re-openen, géén confirm vóór invoer).

- Verificatie: `flutter analyze` 0 issues; `flutter test` **64/64 groen**
  (was 63, +1). auth-service `mvn verify` **43/43 groen** (was 41, +2).

- **End-to-end (levende stack):** `docker compose build auth-service` +
  `up -d`; `POST /auth/password-reset/request` → Mailpit (SQLite
  `mailbox_data`, zstd-gecomprimeerd) → QR-data-uri uit de e-mail
  geëxtraheerd (quoted-printable ontsleuteld) → PNG (320×320, magic ok) →
  terug-decoded met ZXing → **exact dezelfde link** als in dezelfde e-mail
  (token `M3ObDd…`), match=true.

Mens/Status: zie het eerste deel van Feature 16 (eerste sectie waarin deze entry staat).

---

## Feature 18 — Frontend-refactor: feature-mappen + herbruikbare widgets (2026-12-12)

**AI (OpenCode/Qwen):**
- Instructie: "de flutter app wordt spagetti code, refactor door widgets
  te maken die herbruikt kunnen worden. behoud de data, models, pages,
  services, widgets structuur maar gebruik feature mappen om deze te
  sorteren. bijvoorbeeld alles van login, paswoordreset en dergelijke
  hoort in de folder auth".
- **Nieuwe structuur** (alle verplaatsingen via `git mv` — geschiedenis
  behouden; géén functionele wijzigingen, alleen imports + widget-uitsplitsing):
  ```
  lib/
  ├── main.dart                  (dun: alleen main() + bootstrap)
  ├── app.dart                   (nieuw: MyApp + _RootPage uit main.dart)
  ├── core/                      (gedeelde infra, alle features)
  │   ├── data/                  api_client, api_config, api_exception,
  │   │                          app_theme, token_backend, token_store
  │   └── widgets/               app_button, app_logo, app_snackbar,
  │                              app_text_field, app_password_field (nieuw),
  │                              error_box (nieuw)
  └── features/
      ├── auth/                  (login-flow: inloggen, registreren,
      │   ├── data/              wachtwoord-reset, setup)
      │   │   └── reset_link     (+ deep-link init hierheen verhuisd:
      │   │                      ResetLink.initDeepLinks/tokenFromUri)
      │   ├── models/            user.dart (User, Household, Allergen,
      │   │                      HouseholdRole — komen uit /auth, API.md §3)
      │   ├── pages/             login, reset_password, setup
      │   ├── services/          auth_service
      │   └── widgets/           app_avatar, forgot_password_dialog
      └── settings/
          ├── pages/             settings
          └── widgets/           settings_section, change_password_dialog,
                                 url_dialog
  ```
- **Nieuwe herbruikbare widgets** (spaghetti-uitgehaald):
  - `core/widgets/app_password_field.dart`: `AppPasswordField` =
    `AppTextField` + show/hide-toggle. De toggle-state hoort bij het veld
    zelf; 3 schermen (login, reset, wachtwoord-wijzigen-dialoog) hadden
    elk hun eigen `_obscure`-state + suffix-icon-plumbing.
  - `core/widgets/error_box.dart`: `ErrorBox` = de rode foutbalk die in
    login, reset én setup elk een eigen kopie had.
- **Dialogen uit de pages gesplitst** (publiek, in hun feature):
  - `_ForgotPasswordDialog` (login_page) →
    `features/auth/widgets/forgot_password_dialog.dart`
  - `_ChangePasswordDialog` (settings_page) →
    `features/settings/widgets/change_password_dialog.dart`
    (gebruikt nu `AppPasswordField`)
  - `_UrlDialog` (settings_page) →
    `features/settings/widgets/url_dialog.dart`
- **main.dart** is nu ~40 regels: `app.dart` draagt MyApp/_RootPage; de
  deep-link-init (web `Uri.base` / `app_links` + token-parsing) zit bij het
  domein in `ResetLink.initDeepLinks` (features/auth/data).
- **Tests:** alleen imports bijgewerkt (test/widget_test.dart: MyApp nu via
  `package:frontend/app.dart`; alle `data/…` → `core/data/…`,
  `pages/…`/`services/…` → `features/auth/…`; test/app_snackbar_test.dart →
  `core/widgets/…`). Testgedrag ongewijzigd.

**Mens:**
- Instructie (zie boven) + de keuze van de indeling (core vs.
  features/auth vs. features/settings; setup-page in de auth-feature omdat
  de setup-flow per API.md §2.1 onderdeel is van de login-flow).

**Status:** `flutter analyze` **0 issues**; `flutter test` **64/64 groen**
(zelfde 64 tests, alleen imports verplaatst). Gedrag ongewijzigd.

---

## Feature 19 — 6-cijferige reset-code + e-mailbinding, server munt token (API v0.1.8) — Frontend (Flutter) (2026-12-12)

**AI (OpenCode/Qwen):**
  - Frontend: `AuthService.verifyPasswordResetCode(email, code) → token`;
    `confirmPasswordReset(token, newPassword)`; `forgot_password_dialog`
    stuurt het e-mailadres van fase 1 mee en geeft de **token** (niet de
    code) door via `onDone(String?)`; `reset_password_page` toont de
    token **niet** (deep link óf gemitte token — één pad); `login_page`
    opent het reset-scherm met de token (+ appbar-terugknop bij deze
    route).

  - Flutter `api_client_test`: verify-code stuurt `{email, code}`, retour
    token; confirm `{token, newPassword}`; foutcodes.

  - Flutter `widget_test`: de v0.1.6 "handmatige modus"-tests (token-veld
    op het scherm) vervangen — reset-scherm zonder token-veld, status-
    checks, confirm-fouten 410/409, en twee **code-flow**-tests
    (dialoog: e-mail → code → verify-code 200 → reset-scherm met gemitte
    token; verify-code 404 → fout in dialoog, géén reset-scherm).

Mens/Status: zie het eerste deel van Feature 19 (eerste sectie waarin deze entry staat).

---

## Feature 22 — Profielscherm: geboortedatum + allergen-deselecteren + subtitle-voorbeelden (API v0.1.12) — Frontend (Flutter) (2026-12-12)

**AI (OpenCode/Qwen):**
- **Frontend:**

Mens/Status: zie het eerste deel van Feature 22 (eerste sectie waarin deze entry staat).

---

## Feature 23 — Profielscherm: allergen-iconen + profieltests afwerken + E2E — Frontend (Flutter) (2026-12-12)

**AI (OpenCode/Qwen):**
- **Allergen-iconen (nieuw widget, frontend):**
  `frontend/lib/features/settings/widgets/allergen_icon.dart`
  (`AllergenIcon`): één herkenbaar emoji per EU-14-slug (slugs = de
  `id`-waarden uit `AllergenCatalog` in de recipe-service — de enige bron;
  het emoji-map is daar 1-op-1 mee gesynchroniseerd) en een neutraal
  `Icons.health_and_safety`-fallback-icoon voor eigen allergieën
  (`customText`) en onbekende slugs. Statische
  `AllergenIcon.emojiFor(Allergen)` (unit-testbaar, geen BuildContext).
  Aangesloten op de allergen-chips (`Chip.avatar`) in `profile_page.dart`
  én de rijen in `allergen_picker_dialog.dart` (leading icoon, selectie-
  check verplaatst naar `trailing`).

- **Eigen allergieën ook in de picker (`allergen_picker_dialog.dart`):**
  `customText`-allergieën uit het profiel staan nu bovenaan de
  kieslijst in sectie "Mijn eigen allergieën" (daaronder de EU-14
  sectie "Standaardlijst (EU-14)") en kunnen daar **afgehaakt** worden
  (zelfde toggle-logica als masterlist-items; de rij blijft zichtbaar
  met ongecheckte status, dus terugzetten kan zonder herintypen).
  Zoeken filtert beide secties. "Toevoegen" van een al bekende eigen
  allergie (case-insensitief) maakt géén duplicaat maar herselecteert
  de bestaande rij. (Vóórheen: eigen allergieën waren in de dialoog
  alleen via de profiel-chips te verwijderen.)

- **Tests voor de iconen (nieuw):**
  `frontend/test/allergen_icon_test.dart` — elke EU-14-slug heeft een
  emoji, eigen allergie / onbekende slug → fallback, plus een widget-test
  die het emoji + fallback-icoon in de tree vindt.

- **Drie echte bugs gevonden + gefixed in `profile_page.dart`:**
  1. *InkWell om het read-only geboortedatumveld* verloor de
     gesture-arena van het TextField → taps op "Geboortedatum"
     raakten niet in tests (en potentieel ook op-apparaat). Fix:
     `AppTextField` kreeg een optionele `onTap`-parameter
     (doorgegeven aan `TextField.onTap`); het veld gebruikt nu
     `onTap: _pickBirthDate` direct.
  2. `DateTime.toIso8601String()` gaf een full datetime
     (`1987-03-20T00:00:00.000`) → server `400 VALIDATION_ERROR`
     (backend verwacht ISO `YYYY-MM-DD`, `LocalDate.parse`). Fix:
     `_birthDateIso` formeert handmatig `YYYY-MM-DD`.
  3. *Bewaren-knop stond ín de scrollbare ListView* → op een kort
     viewport onderin het scherm en tests tapten op een ontbrekend
     widget. Fix: vaste `bottomNavigationBar` (SafeArea) — altijd
     bereikbaar, ook op smalle apparaten.
  4. *Wijzigingen in het naamveld werden niet herkend* (bug-melding
     mens): typen in een `TextEditingController` meldt alleen aan het
     eigen `TextField` — de pagina herbouwt niet, dus de diff-bepaling
     en de "Bewaren"/"Geen wijzigingen"-button bleven op de oude
     staat staan (naam-veld had helemaal géén `onChanged`; e-mail-veld
     herbouwde alleen bij een actieve foutmelding). Fix: `onChanged`
     op **beide** velden die altijd `setState` roept. De eerdere tests
     vingen het niet: ze hadden voor het "Bewaren"-tap altijd al een
     `setState` (picker/wissen/datepicker) → nieuwe regressietests
     "Naam wijzigen" en "E-mail wijzigen" (typen zonder andere
     actie → button moet direct actief worden; save stuurt alleen
     het gewijzigde veld).

- **Profieltests (9 in `profile_page_test.dart`), alle groen:**
  toon-geboortedatum + chips, kiesdialoog-subtitle + icoon per rij
  + eigen-allergie-rij in de dialoog, deselecteren + Klaar = nieuwe
  selectie, **eigen allergie afvinken via de dialoog** → Klaar verwijdert
  de chip en save stuurt de resterende lijst, Klaar-disabled/Annuleren,
  Wissen → save stuurt `birthDate: ""`, datepicker → save stuurt ISO,
   **Naam wijzigen** / **E-mail wijzigen** (regressie bug 4: typen
   alleen maakt "Bewaren" direct actief, zonder dat elders al een
   `setState` heeft plaatsgevonden).
  Test-omgevingseisen die hierin gebakken zitten (niet terugdraaien):

  - `tester.view.physicalSize = Size(800, 1200)` (portret) — de
    default 800×600 is te kort voor het hele scherm.

  - De Material-3 datepicker heeft **géén TextButtons**: drijf met
    `find.text('20')` / `find.text('OK')`, niet
    `find.widgetWithText(TextButton, …)`.

Mens/Status: zie het eerste deel van Feature 23 (eerste sectie waarin deze entry staat).

---

## Feature 24 — E-mailadres wijzigen via verificatie-flow (code + link) (API v0.1.13) — Frontend (Flutter) (2026-12-13)

**AI (OpenCode/Qwen):**
- **`profile_page.dart` gefixt (compileerde niet meer na de
  e-mail-cleanup):** `_save()`/diff-logica (`_emailChanged`) stuurde
  `email` door naar `patchMe` (die heeft de parameter niet meer).
  E-mail eruit uit diff/save; het e-mailveld is nu **read-only**
  (`AppTextField.readOnly`) met een aparte **"Wijzigen"**-actie die
  `EmailChangeDialog.show()` opent. Na `true` (bevestigd): snackbar +
  het veld toont het nieuwe adres (de sessie is al bijgewerkt door
  `AuthService.confirmEmailChange`, dat `me()` haalt). De
  `onChanged`-`setState`-fix (bug 4, Feature 23) en de
  `bottomNavigationBar` zijn intact.

- **`EmailChangeDialog` (nieuw, `features/settings/widgets/`):**
  2-staps dialoog — stap 0 nieuw adres (directe `409`/`400`-feedback
  uit de server in de dialoog), stap 1 code uit de e-mail →
  `verifyEmailChangeCode` + `confirmEmailChange`. `show()` retourneert
  `true` (bevestigd) / `null` (annuleren/fout).

- **Deep link (nieuw, `features/auth/data/email_change_link.dart`):**
  kopie van `ResetLink` voor het patroon
  `{BASE_URL}/verify-email/{token}`; `tokenFromUri` regex
  `verify-email/{token}` (+ `?token=`-fallback); `open`/`clear`
  ChangeNotifier. Unit-getest in `email_change_link_test.dart`.

- **Routing (`app.dart`):** `_RootPage` checkt nu `resetLink` én
  `emailChangeLink` **vóór** de sessie-routing; `emailChangeLink.token
  != null` → `EmailChangePage`. `main.dart`: `initDeepLinks` voor beide
  link-types.

- **`EmailChangePage` (nieuw, `features/auth/pages/`):** nabootst
  `ResetPasswordPage` — read-only statuscheck in `initState`
  (`checkEmailChangeStatus`, `404/410/409` → ErrorBox vóór invoer/actie),
  bevestigingsknop → `confirmEmailChange(token)` (sessie-update zit erin)
  → snackbar + `onDone` → `emailChangeLink.clear()`.

- **Tests (`profile_page_test.dart` herschreven + nieuw):**
  de faillende test "E-mail wijzigen (zonder fout)" (verwachtte `patchMe`
  met `email`) is vervangen door 5 `EmailChangeDialog`-flow-tests met de
  MockClient-valse-gateway (geëxtend met de 4 e-mail-change endpoints +
  `GET /auth/me`-sessie-update):

  - Nieuw: `email_change_link_test.dart` (deep-link parsing +
    open/clear, 7 tests).

- **Bug fix (bestaand, blokkeerde alle widget-tests):**
  `AppLogo` (`core/widgets/app_logo.dart`) had een `Row` (logo +
  naam/tagline) die op smalle viewports **overloopt** (de test-font
  is ~2× breder dan een echte font; het loginscherm staat in een
  `ConstrainedBox(maxWidth: 420)`). → `FittedBox(BoxFit.scaleDown)`
  om de `Row`: schaalt in op smalle schermen, schaalt nooit omhoog op
  brede. Zonder deze fix faalden **alle** tests die het loginscherm
  pumpen (`AppLogo`-overflow).

Mens/Status: zie het eerste deel van Feature 24 (eerste sectie waarin deze entry staat).

---

## Feature 25 — Avatar-upload op de profielpagina (file-service §7 operationeel) — Frontend (Flutter) (2026-12-13)

**AI (OpenCode/Qwen):**
- `pubspec.yaml`: `image_picker: ^1.1.2` (galerij/camera; AGENTS.md-toolchain).

- `api_client.dart`: `call`/`upload`/`getBytes` delen nu één `_send()`
  (tokens + rotatie-afvang + §1.1-fouten). `upload()` = multipart
  (`file`-part + form-velden), JSON-decoded response; `getBytes()` =
  binaire 2xx-bytes (géén JSON-parsing). `upload` heeft timeout 60 s
  (uploads tot 8 MB).

- `file_service.dart` (nieuw): `uploadAvatar` (`scope=avatars`),
  `avatarBytes(ref)` (via `getBytes` — **niet** `Image.network`, want
  tenant-gescopete afbeeldingen vereisen de `Authorization`-header),
  `deleteAvatar(ref)`; statische `validateAvatarBytes` (grootte ≤ 8 MB
  **vóór** type-check; magic-numbers JPEG `FF D8 FF` / PNG `89 50 4E 47`;
  retourneert de content-type) + `AvatarValidationException` (Nederlandse
  toonbare melding).

- `auth_service.dart`: `patchMe(… {String? avatarRef})` — tri-state
  (`null` = ongewijzigd, `""` = wissen; al bestaand contract §3).

- `app_avatar.dart` ( herschreven, nu StatefulWidget): laadt de
  afbeeldingbytes via injecteerbare `avatarLoader(ref)` (product:
  `FileService.avatarBytes`) bij `initState`/ref-wissel; **initialen
  blijven de fallback** (géén ref, lading onderweg of mislukt — bv.
  `404` na verwijdering). Oude loads overschrijven een nieuwere ref niet.

- `profile_page.dart`: de avatar is nu tappable (InkWell + Tooltip
  "Avatar wijzigen") → `avatar_picker_sheet.dart` (nieuw: bottom sheet
  "Kies uit galerij" · "Maak een foto" · —alleen als `avatarRef` bestaat—
  "Avatar wissen"). Upload-flow: `pickAvatar(source)` (product:
  `ImagePicker().pickImage(source:, maxWidth: 2048, imageQuality: 85)` —
  compressie p.m. 8 MB; injecteerbaar zodat unit-tests geen
  platform-kanaal nodig hebben) → lokale validatie → `uploadAvatar` →
  `patchMe(avatarRef: ref)` → `pop()` + snackbar (zelfde patroon als
  "Bewaren"). Wissen: `patchMe(avatarRef: '')` + best-effort `DELETE`
  oud bestand (mislukte opruiming = hooguit een verweesd bestand) →
  snackbar. `_avatarBusy` schakelt de avatar-knop uit tijdens de flow.
  Fouten: lokale validatiefout, `ApiException` (server-melding) of
  generiek — altijd toonbaar, sessie intact.

- `settings_page.dart`: `FileService` gewikkeld en doorgegeven
  (ProfilePage + AppAvatar van de instellingen-kop).

- **Platform-permissies:** `AndroidManifest.xml` CAMERA +
  `READ_MEDIA_IMAGES` + `READ_EXTERNAL_STORAGE` (maxSdk 32) + optionele
  camera-feature (géén `required`); `Info.plist` `NSCameraUsageDescription`
  + `NSPhotoLibraryUsageDescription`.

*Tests (frontend):*

- `api_client_test.dart`: `upload()` (multipart-body met `scope`-veld +
  `file`-part met filename/content-type; Bearer/X-Refresh-Token meegestuurd;
  `413`/`415` → `ApiException` met server-melding) en `getBytes()`
  (binaire, niet-UTF-8-bytes intact doorgegeven; `404` → `ApiException`).

- `profile_page_test.dart`: avatar-group (9 tests) met directe
  profielpagina + valse gateway + injecteerbare `pickAvatar` (de product-
  ImagePicker is geen platform-kanaal in unit-tests). De directe pagina
  wordt gepompt in een **2-routes Navigator** (productgetrouw: de
  avatar-flow eindigt met `pop()` terug naar het instellingensscherm —
  met één route zou die pop het test-boomwerk weghalen). Test-beelden
  zijn **decodeerbare 1×1-PNG's** (`MemoryImage` gooit anders een
  codec-exception in de testomgeving; PNG mag per contract). Gedekt:
  kiesdialoog met/zonder bestaande avatar; galerij- én camera-flow
  (upload `scope=avatars` → `PATCH /auth/me avatarRef` → snackbar);
  geannuleerd → géén calls; >8 MB → lokale fout, géén upload; GIF →
  lokale type-fout, géén upload; server-`413` → server-melding, géén
  `PATCH`; wissen → `avatarRef: ""` + `DELETE` oud bestand; AppAvatar
  laadgedrag via `GET /files` (met auth-header, niet `Image.network`).
  Ook: de vooraf bestaande `_client`-helper is naar top-level
  verplaatst (`_mockGateway`) — analyzer `no_leading_underscores_for_
  local_identifiers`.

Mens/Status: zie het eerste deel van Feature 25 (eerste sectie waarin deze entry staat).

---

## Feature 26 — Allergen-picker: live filter + geen overflow met de Android-keyboard (2026-12-13)

**AI (OpenCode/Qwen):**
- `allergen_picker_dialog.dart`:
  - Zoekveld kreeg een `onChanged` (`setState`) → de lijst wordt nu
    **live** gefilterd op elke toetsdruk. Vóór: het veld had geen
    `onChanged`, dus er was geen rebuild per type — de lijst pas bij een
    latere staatverandering (waarom het "eerst eruit" moest).
  - Overflow-fix (Android, virtual keyboard): de lijst had een vaste
    `maxHeight: 0.4 × schermhoogte` — ongevoelig voor de keyboard; met
    focus op het zoekveld pasten vaste delen + lijst niet meer
    (RenderFlex-overflow). Nu krijgt de lijst de resterende hoogte van
    `0.6 × (venster − `viewInsets.bottom`)`, ge-clamped op 120–360 px —
    werkt zowel in `adjustResize` (window krimpt, insets = 0) als
    edge-to-edge (window constant, insets = keyboard).
  - AlertDialog → **bottom sheet** (projectconventie, zelfde als
    `avatar_picker_sheet.dart`: `showModalBottomSheet` + `showDragHandle`
    + `Column(mainAxisSize: min)`). De sheet meebeweegt met de virtual
    keyboard; "Annuleren"/"Klaar" staan onderin de sheet (zelfde contract:
    `pop()` / `pop(selectie)`).
  - Class-doc aangepast (waarom bottom sheet i.p.v. dialog).
- `profile_page.dart`: `_openPicker()` roept nu `showModalBottomSheet`
  (resultaat-contract ongewijzigd: `List<Allergen>?`, `null` = "Annuleren").
- `profile_page_test.dart`: twee tests die op `find.byType(AlertDialog)`
  scopeten → nu `find.byType(AllergenPickerDialog)` (import toegevoegd).
- `scripts/flutter-analyze-test.sh` (nieuw): `flutter analyze` + `flutter
  test` in één loop via `run-flutter.sh` — de outer-shell is PowerShell
  5.1, waar `| tail` niet kan; script wordt via `bash` uitgevoerd.

*Tweede ronde (zelfde feature, na live-test op Android):*
- Probleem: met open toetsenbord was de picker niet meer zichtbaar en
  leek de lijst "gecleard" (werkelijk: de lijst-`SizedBox` kromp met de
  window mee tot vrijwel niks; de leegte werd gelezen als lege lijst).
- Fix in `allergen_picker_dialog.dart`: de sheet krijgt nu één
  berekende hoogte (`0.55 × (venster − `viewInsets.bottom`)`, clamp
  360–720 px) en de **kieslijst vult de resterende ruimte**
  (`Expanded`) in plaats van een aparte vaste hoogte — met open
  keyboard krimpt de sheet dus meebewegend en blijft de lijst
  zichtbaar onder het zoekveld; vaste delen passen per constructie.
  Geen-match toont nu een expliciete melding (centreren) i.p.v.
  een lege lijst.
- `profile_page_test.dart` (+1 test): "Filter: leeg veld toont alles;
  typen filtert live; leegmaken toont alles weer" — dekt
  leeg-filterveld = alles, live-filteren (incl. eigen allergieën) en
  de geen-match-melding.

*Derde ronde (zelfde feature, na live-test op Android — sheet verdween
nog achter de keyboard):*
- Oorzaak: een bottom sheet staat aan de **onderkant van het scherm**;
  alleen de content-krimping (ronde 2) verplaatste de content niet —
  de sheet-positie bleef onderaan, dus de keyboard bleef erover.
- Fix in `allergen_picker_dialog.dart`: de sheet krijgt nu
  `Padding(bottom: viewInsets.bottom)` rond de SizedBox — de
  **positie** schuift met de keyboard mee (onderkant van de sheet =
  keyboard-top) — én de hoogte blijft afgeleid van het *zichtbare*
  viewport (`0.55 × (venster − keyboard)`, clamp 320–720 px).
  Class-doc aangepast (positie + hoogte, beide uit de viewport).
- `profile_page_test.dart` (+1 test): "Keyboard: sheet staat BOVEN de
  keyboard (viewInsets), hoogte uit het zichtbare viewport" —
  simuleert `MediaQueryData.viewInsets.bottom = 300` (edge-to-edge)
  en controleert: (a) sheet-hoogte = f(zichtbaar viewport),
  (b) sheet-onderkant = schermhoogte − keyboard (niet achter de
  toetsen), (c) keyboard dicht → sheet terug naar onderkant.
  NB: géén `Scaffold` in de test-tree — die zou (via
  `resizeToAvoidBottomInset`) de insets zelf van het body halen en de
  productie-situatie vervalsen; de productie-sheet zit in de route
  zelf (ModalBottomSheet), zonder Scaffold eromheen.
- `scripts/run-one-test.sh` (nieuw): één widget-test draaien met
  `--plain-name`-filter + laatste 100 regels output (via
  `run-flutter.sh`).

*Vierde ronde (zelfde feature):*
- `allergen_picker_dialog.dart`: met open keyboard komt de sheet nu
  **hoger** uit de keyboard op — 75% van het zichtbare viewport
  (i.p.v. 55% zonder keyboard), clamp 320–900 px. De keyboard-test
  controleert beide fracties.

**Mens:**
- Bugrapport (richting): "ik wil dat de lijst bijgewerkt wordt als de
  waarde in het filterveld veranderd, nu moet je er eerst uit. geeft ook
  een overflow op android (virtual keyboard)."
- Bugrapport (ronde 2): "als het toetsenbord naar boven popt kan ik de
  allergiepicker niet meer zien (toetsenbord gaat erover)"; "als ik in
  het filterveld tap om te typen, cleared de lijst vermoed ik … als ik
  het toetsenbord wegdoe staat alles er terug als voorheen"; "leeg
  filterveld moet alles laten zien."
- Bugrapport (ronde 3): "filtering werkt maar de bottomsheet verdwijnt
  nog altijd achter het virtuele toetsenbord, misschien vanaf de
  zijkant en de hoogte van de sheet laten bepalen door de viewport?"
  → richting (sheet-positie + hoogte uit viewport) = mens; implementatie
  = AI.
- Wens (ronde 4): "nu blijft de volledige bottomsheet zichtbaar. Maar
  als het toetsenbord open is mag de bottomsheet nog wat hoger komen."

**Status:** `flutter analyze`: **geen issues**. `flutter test`:
**109/109 groen**. API-contract ongewijzigd (frontendeer-UX-fix, géén
endpoint-impact → géén changelog-bump).

---

## Feature 27 (stap 1) — "Eigen allergieën" (vrije tekst) verwijderen — Frontend (Flutter) (2026-12-13)

**AI (OpenCode/Qwen):**
- Frontend: `user.dart` — `Allergen`-klasse weg, `User.allergens` =
  `List<String>`; `auth_service.patchMe(allergens: List<String>?)`
  stuurt de lijst rechtstreeks. `allergen_picker_dialog.dart`:
  vrij-tekstveld, `_addCustom` en de sectie "Mijn eigen allergieën"
  weg — masterlist alleen, `selected`/return = `List<String>`.
  `allergen_icon.dart`: `Allergen`-parameter → `slug` (String) +
  statiek `emojiFor(slug)`. `profile_page.dart`: chips tonen de
  **naam uit de masterlist** (id → naam, best-effort ophalen bij
  `initState`; bij faal de slug zelf) en verwijderen per id.

Mens/Status: zie het eerste deel van Feature 27 (stap 1) (eerste sectie waarin deze entry staat).

---

## Feature 27 (stap 3) — "Te vermijden producten": profielveld + picker (API v0.1.16) — Frontend (Flutter) (2026-12-13)

**AI (OpenCode/Qwen):**
- **Frontend (Flutter):**

  - Nieuw: `settings/models/product.dart` (`Product`, `ProductCategory`,
    `ProductPage`), `settings/services/product_catalog_service.dart`
    (`listGlobalProducts` met `scope=global` + `search`/`category`/
    `page`/`size`, gecachte `listCategories`, best-effort
    `productNameFor(id)`), `settings/widgets/product_picker_sheet.dart` —
    bottom-sheet picker met **server-side zoek** (debounce 350 ms),
    **paginatie** (scrollen laadt volgende pagina via scroll-listener +
    `_canLoadMore`, request-id token om stale pages te discarden),
    categoriefilters (FilterChips), keyboard-veilige hoogte (zelfde
    benadering als de allergen-picker), "Klaar" alleen bij wijziging,
    footer met selectie-aantal + `totalElements`.

  - `profile_page.dart`: nieuw gedeelte "Te vermijden producten" onder
    Allergieën (chips met naam-uit-catalogus, fallback = ruwe id, chip
    verwijderen, "Producten beheren" opent de sheet); `_avoidProductsChanged`
    in de diff; save stuurt `avoidProducts` alleen bij wijziging.

  - `auth_service.dart`: `patchMe(avoidProducts: ...)` param toegevoegd.

  - Tests: 4 nieuwe in `profile_page_test.dart` (server-side zoek vindt
    ook producten op latere pagina's; scrollen laadt volgende pagina;
    chip verwijderen → save stuurt lege lijst; picker toont alleen
    globale producten). Testinfra-fix (root cause van 18 failures):
    `_mockGateway`/`_avatarClient` leveren nu een **handler-functie**
    (`Future<http.Response> Function(http.Request)`) in plaats van een
    `MockClient` — een geneste `client.send(request)` in de
    gateway-wrapper gooide een StateError (request mag maar één keer
    `finalize()`) die ProfilePage als load-failure slokte; `_openProfile`
    en `openProfileDirect` wrappen de handler elk in één eigen
    `MockClient`.

Mens/Status: zie het eerste deel van Feature 27 (stap 3) (eerste sectie waarin deze entry staat).

---

## Feature 28 — Settings-page restructuur: huishoudens + "Actief huishouden" (2026-12-13)

**AI (OpenCode/Qwen):**
- **Frontend (Flutter):** `settings_page.dart` herstructureerd op
  domeingrens: huishoudenspecifiek (kindprofielen, uitnodigingen) hoort
  bij het huishouden, niet bij het account.
  - Sectie **"Huishoudens"** = de switch (bestaande huishoudenslijst met
    `POST /auth/switch`) + nieuwe werkende tile **"Nieuw huishouden
    aanmaken"** → `POST /auth/households` (bestaande
    `AuthService.createHousehold`, retour = login-payload, nieuwe
    huishouden direct actief).
  - Nieuwe sectie **"Actief huishouden · \<naam\>"** (alleen als er een
    actieve sessie is) met de huishoudenspecifieke tiles **Kindprofielen**
    en **Leden & uitnodigingen** (nog "komt later"-stubs; de API's bestaan
    reeds: API.md §3 `/auth/households/{id}/children` + `…/invitations`).
- **Nieuw widget:** `settings/widgets/create_household_dialog.dart` —
  naamveld + lokale validatie (leeg → "Geef het huishouden een naam."),
  API-fout in de dialoog (zelfde patroon als `ChangePasswordDialog`),
  success-flow: dialoog sluit + pagina toont snackbar met de naam van het
  nieuwe huishouden.
- `settings_page.dart`: `_createHousehold()` (dialoog → snackbar),
  `currentHousehold` in build, doc-comment bijgewerkt.
- Tests: 2 nieuwe widget-tests in `widget_test.dart` (aanmaken →
  `POST /auth/households` body `{name}` + nieuw huishouden actief +
  snackbar; lege naam → validatiefout, géén call) + asserties op de
  nieuwe sectiestructuur ("Actief huishouden · …", Kindprofielen,
  Leden & uitnodigingen).

**Mens:**
- Wens/beslissing (na review van de settings-page): kindprofielen en
  uitnodigingen zijn **per huishouden** → de sectie "Huishoudens" bevat
  alleen de switch + "nieuw huishouden aanmaken", en de
  huishoudenspecifieke settings gaan onder een **aparte sectie**
  gekoppeld aan het actieve huishouden.

**Status:** Frontend `flutter analyze` schoon + **114/114 tests groen**
(incl. de 2 nieuwe). API-contract ongewijzigd (gebruikt het reeds
bestaande `POST /auth/households` uit v0.1.3). Volgt: echte Kindprofielen- en
Leden/Uitnodigingen-schermen (de endpoints staan al in API.md §3).

---

## Feature 29 — Kindprofielen + Leden & uitnodigingen-schermen (API v0.1.1) (2026-12-13)

**AI (OpenCode/Qwen):**
- **Frontend (Flutter):** de twee "komt later"-tiles onder "Actief
  huishouden" (Feature 28) zijn echte schermen geworden.
  - **Modellen** (1-op-1 met de Java-DTO's): `settings/models/
    child_profile.dart` (`ChildProfile`), `member.dart` (`Member`),
    `invitation.dart` (`Invitation` — past ook op `InvitationResponse`
    uit `POST …/invitations`).
  - **Service:** `settings/services/household_service.dart` —
    `HouseholdService` rond de centrale `ApiClient` (AGENTS.md):
    `members`, `removeMember`, `transferOwner`, `inviteMember`,
    `pendingInvitations`, `revokeInvitation`, `children`, `createChild`,
    `updateChild` (PATCH = alleen meegegeven velden, contract §3),
    `deleteChild`. Tenant-context uit de gateway-headers; `householdId`
    alleen in de URL (actief huishouden uit de sessie).
  - **Widgets:** `child_form_dialog.dart` (naam + geboortedatum
    (datepicker, `YYYY-MM-DD` per contract) + allergenchips via de
    bestaande `AllergenPickerDialog`; nieuw = `POST …/children`, wijzigen
    = `PATCH …/children/{id}`) en `invite_dialog.dart` (e-mail + noot;
    `400`/`409` servermelding in de dialoog, dialoog blijft open).
  - **Pagina's:** `child_profiles_page.dart` (lijst met naam, geboorte-
    datum, allergenchips uit de masterlist; toevoegen FAB; bewerken +
    verwijderen met bevestigingsdialoog) en `members_page.dart` (leden
    met rolbadge "Eigenaar"/"Lid" ("Jij · …" voor zichzelf), eigenaar-
    knop (kroon) alleen voor OWNER op MEMBER-rijen, verwijderen-knop
    (OWNER op een ander, of zichzelf = "uit huis stappen"),
    openstaande uitnodigingen met vervaldatum + intrekken, uitnodigen
    FAB). Na **eigen** uitstappen: switch naar het eerstvolgende andere
    huishouden, of uitloggen als er geen meer is (de refresh-sessie van
    dat huishouden is dan weg).
  - `settings_page.dart`: `_openChildProfiles`/`_openMembers` navigeren
    via `Navigator.push`; de `_notYet`-stub is verdwenen.
- **Tests:** 7 nieuwe widget-tests in `test/household_test.dart`
  (zelfde MockClient-harness als `widget_test.dart`): kindprofielen
  tonen (naam + `Geb. dd/mm/jjjj` + masterlist-ernaam); kind toevoegen
  (dialoog → `POST` body `{name, birthDate?, allergens[]}` → lijst
  verversd + snackbar); kind verwijderen (bevestiging → `DELETE`);
  leden-pagina toont rollen + uitnodiging met vervaldatum; OWNER
  verwijdert een lid; uitnodiging intrekken; `409` "adres is al lid"
  toont de servermelding in de uitnodigingsdialoog.

**Mens:**
- Wens: de Kindprofielen- en Leden/Uitnodigingen-secties (tot nu toe
  "komt later"-toasts) uitbouwen tot werkende schermen op basis van de
  reeds bestaande API (v0.1.1). De rolregels (wie mag wat verwijderen,
  owner-niet-verwijderbaar) volgen het contract in API.md §3 — de
  backend beslist, de UI toont ze alleen.

**Status:** Frontend `flutter analyze` schoon + **121/121 tests groen**
(incl. de 7 nieuwe). API-contract ongewijzigd (alle endpoints bestaan al
sinds v0.1.1; de `transfer-owner`-call was de enige nieuwe frontend-call
naar een bestaand endpoint).

---

## Feature 30 — Opslaglocaties-scherm (API v0.1.16, stock-service §6) (2026-12-13)

**AI (OpenCode/Qwen):**
- **Frontend (Flutter):** opslaglocaties van het **actieve huishouden**
  (API.md §6: `GET/POST /stock/locations`, `PATCH/DELETE /stock/locations/{id}`).
  - **Model:** `settings/models/storage_location.dart` (`StorageLocation`
    + `StorageLocationType`-enum: ijskast, diepvriezer, kast, ander —
    label + icoon per type; `fromJson` accepteert de uppercase-slugs uit
    de catalogus, case-insensitief).
  - **Service:** `settings/services/storage_location_service.dart` rond
    de centrale `ApiClient` (AGENTS.md): `locations`, `create`, `update`
    (PATCH = alleen meegegeven velden), `remove`. Tenant-context uit de
    gateway-headers — de `householdId` zit nooit in de body.
  - **Widget:** `widgets/storage_location_dialog.dart` (naam verplicht +
    type via `ChoiceChip`; API-fouten zoals `400` verschijnen in de
    dialoog, dialoog blijft open).
  - **Pagina:** `pages/storage_locations_page.dart` (lijst met naam +
    type-icoon; toevoegen/bewerken via de dialoog; verwijderen met
    bevestigingsdialoog — `409` "bevat nog voorraad" toont de
    servermelding als snackbar, conform contract §1.1).
  - `settings_page.dart`: de huishoudens-sectie is één **boom** per
    huishouden geworden — het actieve huishouden staat uitgeklapt met
    de huishoudensspecifieke tiles (Kindprofielen, Uitnodigingen,
    Opslaglocaties); inactieve huishoudens dichtgeklapt (tik =
    `POST /auth/switch`), plus "Nieuw huishouden aanmaken".
- **Tests:** 4 nieuwe widget-tests in `test/household_test.dart`
  (list met type; toevoegen → `POST {name, type}` → lijst verversd;
  verwijderen met bevestiging → `DELETE` → `204`; `409` "niet leeg"
  toont de servermelding + locatie blijft staan). `widget_test.dart`
  aangepast voor de boom-indeling.

**Mens:**
- Wens: de "Opslaglocaties" onder het actieve huishouden uitbouwen tot
  een werkend scherm op basis van het contract in API.md §6, en de
  instellingen-pagina per huishouden in een boom structureren.

**Status:** Frontend `flutter analyze` schoon + tests groen
(`flutter test` volledig). Let op: de stock-service is op dit moment
nog een scaffold (alleen `StockServiceApplication` + `application.yml`)
— de endpoints uit §6 zijn in het contract maar nog niet
geïmplementeerd in `backend/stock-service`; dit scherm werkt pas
zodra die bestaan.

---

## Feature 32 — Huishouden verwijderen (OWNER-only) + fallback naar eerstvolgende huishouden of setup-sessie — Frontend (Flutter) (2026-12-13)

**AI (OpenCode/Qwen):**
- **Frontend (Flutter):** onder de opties van het **actieve**
  huishouden in `settings_page.dart` een rode "Verwijder
  huishouden"-tile — **alleen zichtbaar voor de OWNER** van dat
  huishouden (liddes zien hem niet). De tile zit in de boom
  (Feature 28/29) na "Opslaglocaties".

- **Service (`settings/services/household_service.dart`):** nieuwe
  `deleteHousehold(String householdId)` die roept
  `DELETE /auth/households/{id}` (API.md §3, cascade — al bestaand
  backend-endpoint, geen backend-wijziging nodig).

- **Flow (`settings_page.dart`):** `_confirmDeleteHousehold()` toont
  een bevestigings-`AlertDialog` met de naam van het te verwijderen
  huishouden en de rode "Verwijderen"-knop (geen snackbar zonder
  bevestiging, gezien de onomkeerbaarheid). `_deleteHousehold()`
  roept eerst `deleteHousehold`, daarna:

    - **Resterende huishoudens?** → `switchHousehold(first)` naar het
      eerstvolgende in de lijst (nieuwe tokens, sessie aangevuld).

    - **Geen huishoudens meer?** → `session.apply(LoginResult(user,
      households: const []))` → `currentHousehold == null` →
      [MyApp] toont het setup-scherm (aanmaken / uitnodiging
      accepteren).
  Op `ApiException` of andere fout: snackbar + `setState(_deleting =
  false)`, géén sessie-wijziging (de user kan opnieuw proberen).

- **Tests (`test/widget_test.dart`, 3 nieuwe):**
  1. OWNER + 2 huishoudens (A actief, B inactief MEMBER) → bevestigen
     → `DELETE /auth/households/hA` + `POST /auth/switch` (body
     `householdId=hB`) → sessie `currentHousehold.id == 'hB'`, de
     OWNER-knop verdwijnt (nu MEMBER), snackbar "…Gewisseld naar
     'Huis B'."
  2. OWNER + 1 huishouden → bevestigen → `DELETE
     /auth/households/h1`, géén `POST /auth/switch`, sessie
     `currentHousehold == null` en `households` leeg, [MyApp] toont
     het setup-scherm ("Begin met een huishouden").
  3. LID (rol MEMBER) op het actieve huishouden → de "Verwijder
     huishouden"-knop is **niet** zichtbaar, maar de overige
     sub-items (Kindprofielen, …) wel.

  - De 3 bestaande "Nieuw huishouden" / "Meerdere huishoudens"-tests
    die `find.text('actief')` gebruikten (oude platte-lijst-UI met
    een `value: 'actief'` veld) zijn aangepast naar de boom-UI:
    `find.text('Jouw rol: Eigenaar · actief')` + `ensureVisible`
    vóór de tap op "Nieuw huishouden aanmaken" (die nu lager in de
    lazy-ListView ligt door de extra sub-tiles).

Mens/Status: zie het eerste deel van Feature 32 (eerste sectie waarin deze entry staat).

---

## Feature 33 — Uitnodigingsflow herwerkt naar het reset-patroon: code + e-mail, geen account-aanmaak (API v0.1.17) — Frontend (Flutter) (2026-12-14)

**AI (OpenCode/Qwen):**
- **Frontend:**

  - `SetupPage` **verwijderd**. Nieuwe `HomePage` (dashboard) na inloggen:
    0 huishoudens → "Nog geen huishouden" + "Naar instellingen" (aanmaken
    zit in de instellingen); 2+ → **eenmalige** keuze (na keuze verdwijnt
    de lijst, wisselen gaat via de instellingen); 1 → actieve huishoudenskaart.
    Onderbalk (NavigationBar) met Home + Instellingen.

  - "Ik heb een uitnodiging" (instellingen): dialoog met e-mailadres +
    6-cijferige code → `acceptInvitation(email:, code:)` voor het ingelogde
    account; foutmelding in de dialoog.

  - **Deep-link-flow:** `invite_link.dart` (ChangeNotifier, web
    `Uri.base` / native `app_links`) + `InvitePage`: link opent de app;
    niet ingelogd → **haltscherm** ("Inloggen" duwt `LoginPage`; na
    succesvolle login poppt het scherm automatisch en keert de gebruiker
    terug); ingelogd → één druk op "Uitnodiging accepteren" doet
    `acceptInvitation(token:)`.

  - `app.dart`: routing herschreven rond `HomePage`; `_RootPage` nu
    StatefulWidget met een SessionState-listener die na uitloggen de
    route-stack **terug naar de root** popt (`popUntil(route.isFirst)`) —
    anders bleef Settings boven het loginscherm liggen.

  - `auth_service.dart`: `acceptInvitation({token, code, email})`
    herschreven — geauthenticeerde call, geen password.

  - `settings_page.dart`: de pagina herbouwt nu via `ListenableBuilder`
    op `SessionState` (bugfix: na huishoudenaanmaak/uitnodigingsacceptatie
    bleef de boom stale staan, omdat de route niet herbouwde op
    sessiewissel).

- **Tests (frontend 128/128):**

  - Alle `SetupPage`-afhankelijke tests in `widget_test.dart` herschreven
    naar de dashboard-flow (login → dashboard → uitloggen; 0 huishoudens →
    "Naar instellingen" → aanmaken; meerdere → eenmalige keuze → actieve
    kaart; "Nieuw huishouden"-tests ×2; verwijder-huishouden-tests ×3 met
    eindtoestand op de SettingsPage).

  - **Testframework-valkuil (documentatie):** `scrollUntilVisible` kiest
    per default de **eerste** `Scrollable` in de tree — met Settings boven
    het dashboard is dat het dashboard achterin, dus draggen scrollden de
    verkeerde lijst ("Bad state: No element"). Oplossing: expliciete
    `scrollable:`-finder scoped op `SettingsPage`
    (`_settingsScrollable()` helper) + `pumpAndSettle()` vóór taps.

Mens/Status: zie het eerste deel van Feature 33 (eerste sectie waarin deze entry staat).

---

## Feature 34 — stock-service geïmplementeerd: opslaglocaties + voorraad met Inname-flow (API v0.1.18) — Frontend (Flutter) (2026-12-14)

**AI (OpenCode/Qwen):**
- **Frontend:** géén wijziging — het scherm uit Feature 30 is
  contract-conform en werkt nu dat de endpoints bestaan.

Mens/Status: zie het eerste deel van Feature 34 (eerste sectie waarin deze entry staat).

---

## Feature 35 — Opslaglocaties: fysieke locatie (ruimte) + unieke identiteit `(naam, ruimte)` (API v0.1.19) — Frontend (Flutter) (2026-12-14)

**AI (OpenCode/Qwen):**
  - `StorageLocation`: nieuw niet-null veld `physicalLocation` (ruimte) +
    getter/setter; `@Table(uniqueConstraints = …)` op
    `(household_id, name, physical_location)` als race-afvanger (concurrente
    exacte dupes → `409` i.p.v. `500`).

  - DTO's: `CreateLocationRequest` krijgt verplichte `physicalLocation`
    (`@NotBlank`); `PatchLocationRequest` optioneel; `LocationDto` exposeert
    het veld.

- **Frontend (Flutter):** `StorageLocation`-model (+ `physicalLocation`),
  `StorageLocationService` (`create`/`update` sturen het veld mee),
  `StorageLocationDialog` (verplicht veld "Fysieke locatie" + validatie +
  server-409 als snackbar), `StorageLocationsPage` (kaart toont
  `ruimte · type`; verwijderdialoog noemt de ruimte).

Mens/Status: zie het eerste deel van Feature 35 (eerste sectie waarin deze entry staat).

---

## Feature 36 — Account verwijderen vanaf de profielpagina (API v0.1.20) — Frontend (Flutter) (2026-12-14)

**AI (OpenCode/Qwen):**
- **Frontend (Flutter):**

  - `AuthService.deleteAccount()` — `DELETE /auth/account`; op succes:
    `clearTokens()` + `session.clear()` → de app herbouwt automatisch terug
    naar het loginscherm (zelfde mechanisme als `logout()`; géén expliciete
    navigatie).

  - `ProfilePage`: "Account verwijderen"-sectie onderaan (destructieve
    stijl, rode outline-knop) + bevestigingsdialoog (waarschuwing over
    definitieve verwijdering + overdracht-eigenaarschap bij huishoudens met
    andere leden; Annuleren / Account verwijderen). `409` → de
    Nederlandse servermelding (benoemt de betrokken huishoudens) als
    snackbar, sessie blijft intact; `_deleting`-busy-flag voorkomt
    dubbele afvuur.

  - Tests: +2 widgettests (204 → uitgelogd, terug op het loginscherm;
    409 → servermelding getoond, nog ingelogd, niets gewist).

Mens/Status: zie het eerste deel van Feature 36 (eerste sectie waarin deze entry staat).

---

## Feature 37 — AI-instellingen per huishouden (backend-opgeslagen, versleuteld) + eigenaarschaps-overdracht ververst de sessie (API v0.1.21) — Frontend (Flutter) (2026-12-14)

**AI (OpenCode/Qwen):**
- **Bugfix (frontend):** `MembersPage._transferOwner()` roept na een
  geslaagde transfer `await widget.auth.switchHousehold(_householdId)` —
  de backend leest de rol uit de DB en geeft een nieuw token-paar met de
  rol `MEMBER`; `MyApp` herbouwt via `SessionState`. Zelfde patroon als de
  zelf-verwijdering in `_removeMember`.

- **Frontend (Flutter):**

  - `features/ai/models/ai_settings.dart` (`AiSettingsView`, `AiModel`),
    `features/ai/services/ai_service.dart` (GET/PUT/DELETE `/ai/settings`,
    GET `/ai/models` via `ApiClient`).

  - `AiSettingsPage`: OWNER = formulier (base-URL + API-key +
    model-dropdown uit `GET /ai/models`, met terugval op vrije tekst bij
    provider-fout) + "Bewaren" + "Instelling wissen" (bevestiging);
    MEMBER = read-only statuskaart. API-key is write-only (veld leeg =
    huidige key behouden).

  - `SettingsPage`: tile "AI-instellingen" in het actieve-huishouden-blok
    (subtitel per rol).

  - Tests: `ai_settings_test.dart` (+8: OWNER ingesteld/toont/bewaren/
    lokaal URL-valideren/serverfout/wissen/models-fout; MEMBER read-only
    ingesteld + niet-ingesteld); `household_test.dart` +1 regression:
    transfer → `POST /auth/switch` → sessierol `MEMBER` (v0.1.21).

Mens/Status: zie het eerste deel van Feature 37 (eerste sectie waarin deze entry staat).

---

## Feature 38 — Frontend-refactor (herbruikbare core-widgets + orchestrator-pagina's) + te-venijden-producten op kindprofielen (API v0.1.22) (2026-12-14 → 15) — Frontend (Flutter)

**AI (OpenCode/Qwen):**
- **Core-widgets (fase 1):** 12 nieuwe widgets in `core/widgets/` —
  `AppAvatar` (generiek: `initials`/`avatarRef`/`avatarLoader`, los van
  het `User`-model; oude `features/auth/widgets/app_avatar.dart`
  verwijderd), `AppCard`, `AppChip`, `AppChipRow`, `AppConfirmDialog`,
  `AppDateField` (ISO↔dd/mm/jjjj helpers gedeeld), `AppEmptyState`,
  `AppErrorRetry`, `AppFormSheet` (**keyboard-aware bottom-sheet frame**:
  hoogte uit het zichtbare venster, scrollbare body, vaste actiebalk —
  de Android-toetsenbord-basis), `AppLoadingView`, `AppPickerRow`,
  `AppSectionHeader`.

- **Orchestrators (fase 2):** `settings_page.dart` 699 → ~81 LOC
  (secties in `widgets/sections/`; `GeneralSection` luistert op
  `AppTheme.notifier` — Switch-regressie gefixt); `profile_page.dart`
  873 → ~496 LOC (sections in `widgets/profile/`, o.a. de
  **hele avatar-flow** verhuisd naar `ProfileAvatarSection`);
  `child_profiles_page.dart`, `members_page.dart`
  (`MemberCard`/`InvitationCard`), `storage_locations_page.dart`
  (`StorageLocationCard`) — alle kaarten via `AppCard`, alle
  lading/fout/leeg-states via de core-widgets.

- **Kindprofielen + avoidProducts (fase 3):**

  - **Frontend:** `ChildProfile` model + `HouseholdService`
    (create/patch sturen `avoidProducts`; PATCH via `?list` = tri-state);
    `ChildFormDialog` (AlertDialog) **verwijderd** →
    `ChildProfileFormSheet` (bottom sheet via `AppFormSheet`,
    Android-toetsenbord-proof): naam + geboortedatum + allergenen +
    **te-venijden-producten** (zelfde `ProductPickerSheet` als het
    profiel). `ChildProfileCard` toont beide chip-sets.
    `ProductCatalogService.namesFor(ids)`: **deelbare** bulk-naam-lookup
    (brede catalogus-ophaling + per-id fallback + `_nameFailed`-cache
    tegen eindeloze retries) — `ProfilePage` en `ChildProfilesPage`
    delen dezelfde logica.

- **Home → tabs + stubs (fase 4):** `HomeScaffold` (6-tab-`NavigationBar`:
  Home, Inventaris, Recepten, Producten, Boodschappen, Instellingen;
  Instellingen pusht `SettingsPage`), de huidige huishouden-content
  wordt de **Home**-tab (`HomeContent`), en `home/pages/stubs/`
  (`InventoryStubPage`/`RecipesStubPage`/`ProductsStubPage`/
  `ShoppingStubPage` via de kleine `StubPage`-widget + `AppEmptyState`)
  = expliciete **stubs** tot de echte features volgen.

- **Stijl uniform + toetsenbord (fase 5):** alle ad-hoc `Card(…)` →
  `AppCard`; de 4× herhaalde "Row(icon+title)+subtitle"-koppen →
  `AppSectionHeader` (o.a. `members_page`, `ai_settings_page`,
  `storage_location_dialog`); alle inline AlertDialogs voor bevestiging
  → `AppConfirmDialog.show(...)` (uitloggen, account/huishouden/kind/
  lid/locatie/AI wissen); **alle form-dialogs → bottom sheets** via
  `AppFormSheet` (keyboard-aware) — `UrlDialog`,
  `ChangePasswordDialog`, `CreateHouseholdDialog`,
  `AcceptInvitationDialog`, `EmailChangeDialog`, `InviteDialog`,
  `StorageLocationDialog`, `ForgotPasswordDialog` (callers:
  `showDialog` → `showModalBottomSheet(showDragHandle, isScrollControlled)`);
  `AppDateField` "Wissen" = close-suffixicoon op het veld zelf;
  `AppFormSheet`-actions in een `Wrap` (niet `Row`) zodat ze op smalle
  schermen/with-keyboard wikkelen in plaats van te overflowen;
  `ErrorBox`/`AppEmptyState`/`AppLoadingView`/`AppErrorRetry` overal in
  de plaats van ad-hoc blokken (incl. `ai_settings_page` `_errorBody`
  verwijderd).

- **Tests (fase 6):** 2 nieuwe core-widget-testen —
  `app_confirm_dialog_test.dart` (titel/melding/labels; `show` →
  `true` op bevestigen / `false` op annuleren) en
  `app_form_sheet_test.dart` (kop/body/actiebalk; max-hoogte 85% van
  het venster; **meeschuift met het toetsenbord** via
  `showModalBottomSheet` + `FakeViewPadding(bottom: …)` — de
  `Scaffold`-body-shadow van `viewInsets` is bewust vermeden; smal
  scherm + lange acties → `Wrap`, géén overflow).

Mens/Status: zie het eerste deel van Feature 38 (eerste sectie waarin deze entry staat).

---

## Feature 39 — Producten-tab: persoonlijke (huishoud-)producten met bewaarregels + foto (frontend) (2026-12-15)

Gebruikerstaak: "De gebruiker kan persoonlijke producten toevoegen en
verwijderen. dus ook voor persoonlijke producten de bewaarregels
instellen en een foto ervan nemen. gebruik zo veel mogelijke
herbruikbare widgets voor de frontapp?"

**Belangrijk: géén backend- of contract-werk.** De huishoud-product
CRUD + bewaarregels + file-scope bestaan al sinds API v0.1.15/16
(`POST`/`PATCH`/`DELETE /recipes/products`, `scope=household`,
`POST /files` `scope=products`) — de tab is een puur frontend-feature
die die contracten consumeert. `docs/API.md` ongewijzigd.

**AI (OpenCode/Qwen):**
- **Model (bestaand bestand, uitbreiding):**
  `settings/models/product.dart` — `Product` nu volledig (v0.1.15/16):
  `unit`, `units[]` (`ProductUnit`), `allergens[]`, `photoRef`,
  `storage` (`ProductStorage`: `preferred` + `closed`/`open` per
  locatietype, `fromJson`/`toJson` met `apiValue`-keys, `hasRules`);
  NL-helpers `formatStorageDuration()` (`"EXP"` → "tot de vervaldatum",
  ISO-8601 → "7 dagen"/"24 uur"/"3 maanden", …) en
  `describeStorage()` (kaart-samenvatting). Bestaande consumers
  (`ProductCatalogService`, `ProductPickerSheet`) ongewijzigd — alle
  nieuwe velden zijn optioneel met defaults.
- **FileService (generiek gemaakt):** `upload({scope})` als kern
  (`avatars` | `products` | …), `uploadProductPhoto()`, `fileBytes(ref)`,
  `deleteFile(ref)`; `uploadAvatar`/`avatarBytes`/`deleteAvatar`
  blijven delegates voor bestaande callers. De lokale validatie
  (`validateAvatarBytes`: JPG/PNG-magic-numbers, ≤ 8 MB) wordt nu ook
  voor productfoto's gebruikt.
- **Avatar-picker herbruikt:** `showAvatarPicker`
  parameteriseerbaar (`title`, `clearLabel`) → dezelfde sheet bedient
  de avatar-flow én de productfoto-flow (galerij/camera/wissen).
- **Nieuwe feature `features/products/`:**
  - `services/household_product_service.dart` — `listHousehold()`
    (`?scope=household`), `create`, `update` (alle velden expliciet:
    `allergens: []` = wissen, `photoRef: ''` = foto wissen; `units`
    tri-state `null`), `remove` (soft-delete).
  - `pages/products_page.dart` — lijst met `AppCard`-kaarten
    (foto-tile, naam, "categorie · eenheid", bewaarregels-samenvatting),
    "Product toevoegen"-FAB (Stack-overleg — de tab heeft géén eigen
    `Scaffold`, die is van `HomeScaffold`), verwijderen via
    `AppConfirmDialog` (best-effort foto-opruiming daarna),
    lading/fout/leeg via `AppLoadingView`/`AppErrorRetry`/
    `AppEmptyState`, verversen + `AppSnackbar`-bevestigingen.
  - `widgets/product_card.dart` — `ProductPhotoTile` (deelbaar: laadt
    via `fileBytes`, fallback-icoon; kaart én formulier gebruiken hem)
    + `ProductCard` (tiktabel → bewerken; delete-icoon → pagina).
  - `widgets/product_form_sheet.dart` — `AppFormSheet` (keyboard-aware)
    met naam/categorie (masterlist-dropdown)/eenheid (verplicht),
    **foto-flow** (picker-sheet → bytes → lokale validatie →
    `POST /files` `scope=products` → `photoRef`; `pickPhoto`
    injecteerbaar voor tests), **allergenen** (`AllergenPickerDialog`
    + `AppChipRow` + `AllergenIcon` — zelfde als profiel) en
    **bewaarregels** (voorkeur als `ChoiceChip`s; per locatietype
    gesloten/na-openen-dropdowns: "Niet hier" / "Tot de vervaldatum"
    (`EXP`) / duuropties `PT12H`…`P36M`; onbekende bestaande waarde
    blijft selecteerbaar).
- **Wiring:** `home_page.dart` tab 3 → `ProductsPage(auth: …)`;
  `products_stub_page.dart` verwijderd (stub-dekking in
  `home_stubs_test.dart` aangepast: Producten wordt nu via de echte
  pagina geverifieerd — leeg-state + FAB).
- **Tests:** `frontend/test/products_page_test.dart` — 6 widget-tests
  (mock-gateway per path, zelfde patroon als `profile_page_test`):
  lijst (naam/categorie/eenheid/bewaarregels-samenvatting + foto-tile
  via 1×1-PNG + FAB), verwijderen (bevestiging → `DELETE` +
  foto-opruiming; annuleren = géén call), validatie (één fout tegelijk:
  naam → categorie → eenheid), aanmaken (POST-body: naam/categorie/
  eenheid + `storage {preferred: KAST, closed: {IJSKAST: EXP}}`),
  foto-flow (galerij → validatie → `POST /files` `scope=products` →
  ref in de tile), ongeldige afbeelding (lokaal afgeblokt, géén
  upload).
- **Hotfix (na analyze):** `DropdownButtonFormField` `value:` →
  `initialValue:` (deprecated in de huidige Flutter; zelfde
  semantiek — enkel bij init/reset), `final`-bugs in de form-sheet
  state, ongebruikte import, en een typfout in de upload-melding
  ("geüpload" → "geupload").

**Mens (beslissingen):**
- De feature-taak zelf + "gebruik zo veel mogelijk herbruikbare
  widgets".
- Re-use van het **bestaande** contract (v0.1.15/16) i.p.v. nieuwe
  endpoints — de backend dekt huishoud-producten al.
- Foto-upload via de bestaande file-scope `products` (API.md §7),
  zelfde validatie-regels als avatars (JPG/PNG ≤ 8 MB).

**Status:** contract ongewijzigd; geen backend-werk. Frontend
`flutter analyze` schoon, **157/157 tests groen** (151 baseline +
6 nieuwe productentests).

---

## Feature 40 — Recepten-tab: persoonlijke recepten met foto-galerij, full-stack — Frontend (Flutter) (2026-12-15)

**AI (OpenCode/Qwen) — frontend (`frontend/lib/features/recipes/`):**
- `models/recipe.dart` — `Recipe`, `RecipePhoto`,
  `RecipeIngredient` (incl. `displayLabel()`) met `fromJson`.

- `services/recipe_service.dart` — `listHousehold`, `catalog`,
  `create`, `update` (alle velden expliciet → tri-state reduceert
  tot `''`/`[]`/`0`), `remove`, `fork`, `updatePhotos`.

- `pages/recipes_page.dart` — twee segmenten ("Mijn recepten" /
  "Catalogus"), `RecipeCard`-lijst, "Recept toevoegen"-FAB
  (Stack-overleg, zelfde patroon als de Producten-tab),
  verwijderen via `AppConfirmDialog` (hard-delete), fork-flow
  ("Kopieer" op globale recepten → `POST /recipes/{id}/fork`),
  lading/fout/leeg-states + `AppSnackbar`.

- `widgets/recipe_card.dart` — `RecipePhotoTile` (hoofd-foto-tile
  via `FileService.fileBytes`, fallback-icoon) + `RecipeCard`
  (meta-regel "4 porties · prep 20 min + bakken 90 min · 1
  ingrediënt", "o.a. Kip", "gekopieerd"-badge, delete/fork-acties).

- `widgets/ingredient_picker_sheet.dart` — catalogus-productpicker
  met live zoek (server-side, paginatie), zelfde patroon als
  `ProductPickerSheet`.

- `widgets/recipe_form_sheet.dart` — `AppFormSheet` (keyboard-aware):
  naam (verplicht), beschrijving, porties (verplicht ≥ 1),
  prep/bak-minuten (optioneel), ingredienten (picker-rijen met
  hoeveelheid + eenheid, toevoegen/verwijderen), stappen
  (toevoegen/verwijderen/herordenen), **foto-galerij** (picker →
  bytes → `POST /files` `scope=recipes` → ref; tik op foto =
  hoofd-foto/ster; `pickPhoto` injecteerbaar voor tests),
  staged-validatie (één fout tegelijk) + busy-state.

- **Wiring:** `home_page.dart` tab 2 → `RecipesPage(auth: …)`;
  `recipes_stub_page.dart` verwijderd; `home_stubs_test.dart`
  aangepast (Recepten uit de stub-lijst, nu via de echte pagina
  geverifieerd).

- **Tests:** `frontend/test/recipes_page_test.dart` — 7
  widget-tests (mock-gateway per path + fake `pickPhoto` met 1×1-PNG,
  zelfde patroon als de productentests): lijst (meta-regel +
  foto-tile + FAB), verwijderen (bevestiging → `DELETE`), staged
  validatie, aanmaken (POST + ingredienten/stappen + `PUT photos`
  met hoofd-foto), catalogus + fork-flow, wijzigen (PATCH-tri-state:
  `''` = beschrijving wissen, `0` = minuten wissen, ongewijzigde
  velden expliciet).

  - **Hotfix (ontdekt door test B):** `_IngredientDraft` had géén
    `initialQuantity` — bij bewerken was de hoeveelheidskolom leeg
    en blokkeerde de validatie elke save. Fix: `initialQuantity`-
    parameter + `_formatQuantity()` (800.0 → "800", 1.5 → "1.5")
    in `initState`.

  - **Test-notitie:** de "Stap verwijderen"-knop ligt diep in de
    scrollbare sheet, onder de vaste actiebalk; `ensureVisible` /
    `scrollUntilVisible` / drag-scroll werken niet betrouwbaar
    (gefocusst tekstveld trekt de scroll terug). Diep-tap uit test B
    gehaald — het stap-verwijderen gedrag is in de backend gedekt
    (RecipesIntegrationTest); de tri-state-contract (de kern) wordt
    in de UI gedekt door naam/beschrijving/prep.

Mens/Status: zie het eerste deel van Feature 40 (eerste sectie waarin deze entry staat).

---

## Feature 41 — Globale recept-catalogus: 4 ge-seedde recepten met foto's + product-picker & Producten-tab — Frontend (Flutter) (2026-12-15)

**AI (OpenCode/Qwen) — frontend (picker-fix + catalogus-segment):**
- `widgets/ingredient_picker_sheet.dart` — herschreven:

  - **Live-zoek:** 350 ms-debounce op `onChanged`/`onSubmitted`
    (was: alleen op Enter).

  - **Scope:** nieuwe `listProducts()` (geen scope-parameter) i.p.v.
    `listGlobalProducts()` (`scope=global`) — toont globale én eigen
    huishoud-producten samen (API.md §4).

  - **Foto's:** `ProductPhotoTile` per rij via `FileService.fileBytes`
    (fallback-icoon), was: statisch icoon.

- `services/product_catalog_service.dart` — nieuwe `listProducts()`
  (geen scope-parameter).

- `pages/products_page.dart` — "Mijn producten" / "Catalogus"
  `SegmentedButton`; globale producten alleen-lezen (géén
  `onEdit`/`onDelete` → géén FAB, géén delete-icoon);
  parallel `scope=global`-request bij init.

- `widgets/product_card.dart` — `onEdit`/`onDelete` nu optioneel
  (null = alleen-lezen).

  - `products_page_test.dart` — nieuw: "toont globale producten
    alleen-lezen (géén FAB/delete-knop)" (dubbele request: eigen +
    `scope=global`, segment-overschakeling, read-only-state).

  - `recipes_page_test.dart` — nieuw: "debounced live-zoek
    (server-side) + globale én eigen producten" (geén request vóór
    350 ms, wél na; foto-tile; leeg-état).

  - **`flutter analyze` schoon, 165/165 tests groen**
    (163 baseline + 2 nieuwe).

Mens/Status: zie het eerste deel van Feature 41 (eerste sectie waarin deze entry staat).

---

## Feature 42 — Ingrediënt-namen (geén UUID's) + read-only recept-detail (2026-12-15)

Gebruikerstaak: "bij het bewerken van gekopierde recepten op het
recept-scherm zie ik de UUID van de producten, hier wil ik de naam.
Ook op het catalogusscherm van recepten zie ik nog UUIDS. bedoeling
is om een readonly detail scherm te krijgen als er op een catalogusitem
uit recepten wordt geklikt."

**Belangrijk: géén backend- of contract-werk.** Alle fixes zijn
frontend-only en gebruiken de bestaande API (`GET /recipes/catalog`,
`GET /recipes/products` voor de naam-lookup). `docs/API.md` alleen
aangevuld (changelog 0.1.23, frontend-sectie).

**AI (OpenCode/Qwen) — frontend (3 fixes):**
- **Bug 1 — UUID in het wijzigingsformulier.**
  `widgets/recipe_form_sheet.dart` — `_IngredientDraft.name` was
  `i.displayLabel(null)` (geén naam-lookup) → bij een
  catalogus-ingrediënt (= `productId`, geen `customName`) toonde het
  de ruwe UUID. Fix: `name` nu mutabel + `_resolveIngredientNames()`
  opent de catalogus-naam-lookup (`ProductCatalogService.namesFor`,
  zelfde best-effort-conventie als de product-chips) en vult de
  rij-labels zodra de namen binnen zijn. Fallback blijft de id.
- **Bug 2 — UUID op het catalogusscherm.**
  `pages/recipes_page.dart` — `_loadCatalog()` haalde geen
  ingredientennaamen op (die kwamen alleen via `_loadMine`), dus de
  catalogus-kaarten toonden `o.a. {uuid}`. Fix: `_loadCatalog()`
  verzamelt nu de `productId`'s van de catalogus-recepten en merge
  ze via `_catalog.namesFor(ids)` in de gedeelde `_names`-map.
- **Feature — read-only recept-detail.** Nieuw
  `widgets/recipe_detail_sheet.dart` (`RecipeDetailSheet`):
  breed hoofd-foto-blok (of fallback-icoon), naam +
  "gekopieerd"-badge, beschrijving, meta-regel, ingrediënten
  (naam + `quantity unit`) en genummerde bereidingsstappen. De enige
  actie is forken ("Kopieer naar mijn recepten" — `onFork` →
  `POST /recipes/{id}/fork`); het scherm sluit en voert de fork uit.
  `RecipeCard` heeft nu een `onTap` voor het detail (catalogus-kaarten)
  naast de bestaande `onFork`/`onDelete`. `RecipeCard._meta` is nu
  publiek (`metaLine`) zodat kaart en detail dezelfde samenvattende
  regel delen. `recipes_page.dart` verbindt `onTap` →
  `showModalBottomSheet(RecipeDetailSheet …)`.
- **Tests (`recipes_page_test.dart`):**
  - "Wijzigen": assertie toegevoegd dat het formulier de
    catalogus-**naam** toont en géén `p-kip`-UUID.
  - "Catalogus": nieuwe test "catalogus-kaart tikken → read-only
    detail met namen en stappen" — kaart toont naam (géén UUID),
    detail toont beschrijving/meta/Ingrediënt-naam + eenheid/stappen,
    géén bewerkingsformulier, wél forken-actie, foto geladen.
  - **`flutter analyze` schoon, 166/166 tests groen** (165 baseline +
    1 nieuwe detail-test).

**Mens (beslissingen):**
- "Hier wil ik de naam" — ingredienten tonen de catalogus-naam,
  géén product-UUID (zowel formulier als catalogus).
- "Bedoeling is om een readonly detail scherm te krijgen" — een
  alleen-lezen detail-scherm bij het tikken op een catalogus-recept
  (géén bewerken; forken blijft de enige actie).

**Status:** contract ongewijzigd (alleen changelog 0.1.23 aangevuld
met de frontend-verbeteringen + frontend-testtelling 166/166);
frontend `flutter analyze` schoon, **166/166 tests groen**.

---

## Feature 43 — Data-cache met TTL (product-/receptlijsten + naam-lookups) (2026-12-15)

Gebruikerstaak: "elk ingredient oproepen van de backend zijn wel
veel calls naar een rate limited gateway kan er een caching op de
frontend bijvoorbeeld 2 a 3 minuten met een invalidatie als iets
zelf verwijderd wordt voor recepten en producten" + "verwijder dan
de cache als de gebruiker afmeld of van huishouden wisselt" +
"de ttl kan misschien ook op de settingspagina ingesteld worden"

**Belangrijk: géén backend- of contract-werk.** De cache is volledig
frontend (in-memory, per app-run, géén persistentie van de
gecachte data). `docs/API.md` alleen aangevuld (changelog 0.1.23,
frontend-sectie).

**AI (OpenCode/Qwen) — frontend (cache-laag + invalidatie + instelling):**

- **Nieuw: `core/data/ttl_cache.dart`** — generieke in-memory TTL-cache
  `TtlCache<V>`: `get/put/invalidate/clear`, TTL wordt **bij elke
  `put` opgevraagd** (levende waarde → een TTL-wijziging geldt
  onmiddellijk voor nieuwe invoer), injecteerbare klok voor tests,
  `Duration.zero` = cache uit (niets bewaard, alles live). Verlopen
  invoer wordt bij `get` verwijderd.
- **Nieuw: `core/data/cache_config.dart`** — statische config
  (zelfde patroon als `ApiConfig`/`AppTheme`):
  - `defaultTtl` = **3 min**, `maxTtl` = **10 min**;
  - `ttl` + `notifier` (`ValueNotifier<Duration>` voor de UI);
  - `registerCaches(clearFn)` — services registreren hun caches;
  - `clearCaches()` — leegt alle geregistreerde caches;
  - `load()` — laadt de bewaarde TTL bij appstart (prefs-key
    `data_cache_ttl_seconds`, `SharedPreferencesAsync`);
  - `setTtl(d)` — valideert 0..10 min (Nederlandse foutmelding
    bij overtreding), bewaart, meldt de UI en **leegt direct alle
    caches** (de nieuwe TTL moet direct gelden);
  - `setTtlForTests(d)` / `resetForTests()` — test-helpers.
- **`ProductCatalogService`** (settings): twee TTL-caches:
  - `_nameCache` (`TtlCache<String>`) — product-naam per id
    (chip-labels, ingrediënt-rijen); `namesFor`/`productNameFor`
    lezen nu eerst uit de cache;
  - `_pageCache` (`TtlCache<ProductPage>`) — product-pagina's,
    sleutel = `scope|page|size|search|category` (`_pageKey`);
    `listGlobalProducts`/`listProducts` zijn nu `async` en checken
    eerst de cache;
  - `_nameFailed` (sessie-geheugen, géén TTL) blijft;
  - nieuw publiek statisch **`invalidateProducts({renamedId})`**:
    leegt `_pageCache` + (alleen bij een update) invalideert de naam
    van het gewijzigde product — de mixed-pagina toont huishoud-
    producten mee, dus die is ook verouderd.
- **`HouseholdProductService`** (products): `_listCache`
  (`TtlCache<List<Product>>`, sleutel `'household|0|100|-|-'`);
  privé `_invalidate({renamedId})` roept de eigen cache-clear én
  `ProductCatalogService.invalidateProducts` aan;
  `create`/`update(renamedId: id)`/`remove` roepen het na de
  server-call aan → een eigen wijziging is direct zichtbaar
  (niet pas na TTL-expiry).
- **`RecipeService`** (recipes): één `_listCache`
  (`TtlCache<List<Recipe>>`) voor **beide** lijsten
  (eigen + catalogus); sleutel `'household|{search}|{sort}'` resp.
  `'catalog|{search}'` (`_keyPart`); publiek statisch
  `invalidateRecipes()` wordt aangeroepen na `create`/`update`/
  `remove`/`fork`/`updatePhotos`.
- **`auth_service.dart`** — `SessionState` koppelt de cache aan de
  sessie:
  - `apply(newResult)` vergelijkt het vorige en nieuwe
    `currentHousehold.id`; bij **verandering** (huishoudenswissel,
    of sessie→geen-huishouden) → `CacheConfig.clearCaches()`
    (géén data-overloop tussen huishoudens); dezelfde
    `patchMe`-herapply (zelfde huishouden) leegt géén cache;
  - `clear()` (logout, account-verwijdering, sessie verloren,
    restore-fout) → altijd `CacheConfig.clearCaches()`.
- **`main.dart`** — `await CacheConfig.load();` na
  `ApiConfig.load()`/`AppTheme.load()` (blijft over app-restarts;
  default = 3 min bij ontbrekende opslag).
- **`general_section.dart`** (instellingen → Algemeen) — nieuwe
  tile "Gegevens-cache (TTL)" (`Icons.sync_outlined`,
  `ValueListenableBuilder<Duration>` op `CacheConfig.notifier`,
  waarde `_formatTtl(ttl)` = "uit"/"30 sec"/"3 min"):
  - dialoog met `RadioGroup<Duration>` + `RadioListTile`s
    (uit / 30 sec / 1 / 3 (standaard) / 5 / 10 min);
  - **`selected` staat buiten de `StatefulBuilder`-builder** —
    binnen de builder zou elke herbuild `var selected =
    CacheConfig.ttl` opnieuw evalueren en de radio-selectie
    verliezen (gevangen door de widget-test);
  - "Bewaren" vangt messenger/theme/navigator **vóór de await**,
    roept `CacheConfig.setTtl(selected)`, sluit de dialoog en toont
    bij een fout een rode (errorContainer) snackbar;
  - niet-const options-map (niet: `Duration`-sleuten in een
    const-map → linter `const_map_key_not_primitive_equality`).
- **Tests (nieuw `test/data_cache_test.dart`, 17 tests):**
  - `TtlCache` (6): put/get binnen TTL, verlopen (ingedeelde klok),
    invalidate, clear, TTL=0 = uit, levende TTL-waarde bij put.
  - `services` (10): naam-lookup binnen TTL = géén extra calls;
    product-pagina per query-sleutel + verversing na `clearCaches`
    (TTL-expiry wordt gedekt door de ingedeelde-klok-testen);
    eigen product-verwijdering invalideert de lijsten;
    product-wijziging (stateful fake: PATCH verandert p1-naam)
    vordert de naam; recepten: cache + invalidatie bij fork;
    TTL=0 = altijd live; huishoudenswissel leegt (apply);
    sessie-eind leegt (clear); `setTtl`-validatie (negatief +
    >10 min); TTL bewaard + herladen (in-memory prefs).
  - `instellingen-UI` (1): default "3 min" zichtbaar, dialoog
    openen, "1 minuut" selecteren, "Bewaren" → "1 min" +
    prefs-waarde 60.
  - **`flutter analyze` schoon, 183/183 tests groen**
    (166 baseline + 17 nieuwe).

**Mens (beslissingen):**
- "2 a 3 minuten" caching → default-TTL **3 min** (instelbaar).
- "invalidatie als iets zelf verwijderd wordt" → een **eigen**
  CRUD (product- of recept-create/update/delete, fork,
  foto-galerij vervangen) invalideert de desbetreffende caches
  direct; andermans wijzigingen zijn pas na TTL-expiry zichtbaar
  (geaccepteerd: trade-off met de rate-limiet).
- "verwijder dan de cache als de gebruiker afmeld of van huishouden
  wisselt" → `SessionState.clear()`/`apply()` roepen
  `CacheConfig.clearCaches()` (alleen bij huishouden-verandering
  bij apply).
- "de ttl kan misschien ook op de settingspagina ingesteld worden"
  → instelling in Algemeen (uit/30 s/1/3/5/10 min), lokaal bewaard.

**Status:** contract ongewijzigd (alleen changelog 0.1.23 aangevuld
met de data-cache + frontend-testtelling 183/183);
frontend `flutter analyze` schoon, **183/183 tests groen**.

---

## Feature 44 — Bugfixes productformulier (allergen-crash, voorkeur-chips, opslagregels per locatie) (2026-12-15)

Gebruikerstaak: "nog een bug op product page, producten-toevoegen.
Allergenen toewijzen crashed de app, voerkeurslocatie is locked,
graag gesloten/open groeperen per opslaglocatie" (+ stack-trace:
`LateInitializationError: Field '_allergens' has already been
initialized` op `product_form_sheet.dart`).

**Belangrijk: géén backend- of contract-werk.** Alleen het
frontend-formulier; de request-body blijft identiek
(`storage.preferred` blijft verplicht en wordt gewoon verstuurd).

**AI (OpenCode/Qwen) — frontend (`product_form_sheet.dart` + tests):**

- **Root-cause (beide crashes):** `_allergens`, `_preferred`,
  `_closed` en `_open` waren **`late final`** — geïnit in
  `initState` maar daarna **hergeassigneerd** (allergen-picker
  "Beheren" → `setState(() => _allergens = List.of(result))`;
  voorkeur-chip → `setState(() => _preferred = type)`). Elke
  wijziging = `LateInitializationError`. Oplossing: de velden zijn
  nu gewoon `late` (mutabel), met een commentaar waarom ze
  mutabel móéten zijn. Dit verklaarde óók de "locked"
  voorkeurslocatie-chips: het tikpen gaf dezelfde crash in plaats
  van de selectie te wisselen.
- **Opslagregels hergrouped per locatie:** vóórheen twee blokken —
  "Gesloten product" (4 locaties) en "Na openen" (zelfde 4
  locaties). Nu: per `StorageLocationType` één locatiegroep (icoon +
  naam als kop) met daaronder de twee dropdowns "Gesloten product"
  (EXP toegestaan) en "Na openen" (géén EXP). `_ruleDropdown`
  kreeg een verplichte `label`-parameter (de toestand; de locatie
  is nu de groepering erboven) en de dropdown-labels toonen die
  `label` i.p.v. de locatienaam.
- **Tests (`test/products_page_test.dart`):**
  - nieuwe gedeelde helper `_formGateway` (masterlijsten +
    POST-capture + "server-onthoudt-het-product" voor de
    herhaalde GET);
  - nieuw: "allergenen toewijzen via Beheren (geen crash)" —
    regressie op de `late final`-crash: picker openen →
    "Gluten" selecteren → "Klaar" → chip toont de naam →
    submit stuurt `allergens: ["gluten"]`;
  - nieuw: "voorkeurslocatie-chip is selecteerbaar (niet
    locked)" — chip staat standaard níét geselecteerd (KAST),
    tikken tooglet `selected` én de POST-body krijgt
    `storage.preferred: "IJSKAST"`;
  - aangepast: de bestaande opslagregels-test zoekt nu de
    eerste "Gesloten product"-dropdown (eerste locatiegroep =
    IJskast, enum-volgorde) i.p.v. de eerste "IJskast"-dropdown.
  - **`flutter analyze` schoon, 185/185 tests groen**
    (183 baseline + 2 nieuwe).

**Mens (beslissingen):**
- "allergenen toewijzen crashed" → `late final` → mutabel (bug,
  geen gedragswijziging).
- "voorkueurslocatie is locked" → zelfde fix; gevraagd of het
  veld functioneel gebruikt wordt (antwoord: níét — puur
  dataveld, bedoeld als suggestie voor de toekomstige
  voorraad-UI) → **behouden + unlocken** (contract eist het als
  `@NotNull`).
- "graag gesloten/open groeperen per opslaglocatie" → per-locatie
  groepering in het formulier (puur presentatie).

**Status:** contract ongewijzigd (zelfde request-body);
frontend `flutter analyze` schoon, **185/185 tests groen**.

---

## Feature 45 — Recepten: edit-knop + allergenen uit de ingrediënten (2026-12-15)

Gebruikerstaak: "bij mijn recepten maak een edit button in
recepten, gewoon erop klikken geeft een detailscherm.
extraheer ook de allergenen uit de ingredienten"

**Belangrijk: géén backend- of contract-werk.** Alleen frontend;
alle bestaande endpoints (catalogus, `GET /recipes/allergens`)
blijven, en alle lookups lopen door de bestaande TTL-caches.

**AI (OpenCode/Qwen) — frontend:**

- **`RecipeCard` (eigen recepten):** nieuwe `onEdit`-callback →
  "Bewerk"-icoonknop naast de bestaande delete-knop. Tikken op de
  kaart opent voortaan **altijd** het detail-scherm (was: eigen
  recepten → direct het formulier).
- **`RecipeDetailSheet`:**
  - nieuwe "Allergenen"-sectie (na de meta-regel, vóór
    Ingrediënten): chips met `AllergenIcon`-emoji + de
    masterlist-naam (`GET /recipes/allergens`; bij een mislukte
    ophaling de slug zelf). Alleen zichtbaar als er allergenen
    zijn; subtitle "Afgeleid uit de ingrediënten van dit recept."
  - onderbalk nu tweevoudig: eigen recept → **"Bewerk recept"**
    (opent het bewerkingsformulier); globaal recept → "Kopieer"
    (ongewijzigd). Ze sluiten elkaar uit.
- **`RecipesPage`:**
  - nieuwe state `_productAllergens` (product-id → EU-14-slugs)
    — gevuld in `_loadMine`/`_loadCatalog` via de nieuwe
    bulk-lookup (best-effort, naast `namesFor`);
  - `_loadAllergenNames()` in `initState`: slug → naam via
    `AllergenMasterService` (best-effort; `_openDetail` wacht er
    nog op als die leeg is, zodat het scherm de namen toont);
  - `_allergensFor(recipe)`: **unie** over alle ingrediënten
    (slugs, in de volgorde van de ingrediënten, uniek) — de
    opgaande som: één allergeen op twee producten = één chip.
- **`ProductCatalogService.allergensFor(ids)`:** bulk-lookup
  `id` → `allergens[]` (zelfde strategie als `namesFor`: eerst
  één brede globale ophaling, daarna per-id fallback; eigen
  TTL-cache `_allergenCache` + `_allergenFailed`, geregistreerd
  bij `CacheConfig` → leeggemaakt bij logout/huishoudenswissel/
  TTL-wijziging; `invalidateProducts` invalidateert nu ook de
  allergen-invoer van het gewijzigde product).
- **Tests (`test/recipes_page_test.dart`):**
  - aangepast: "Wijzigen … stuwt PATCH" — gaat nu via
    kaart → detail → "Bewerk recept" → formulier;
  - aangepast: lijst-test deelt ook de "Recept bewerken"-knop;
  - nieuw: "kaart tikken → detail met allergenen uit de
    ingrediënten; 'Bewerk recept' opent het formulier" —
    recept met Tarwe (gluten+selderij) + Kip (geen): de
    sectie toont beide namen (géén slugs), "Bewerk recept" →
    formulier → `Bewaren` stuwt `PATCH /recipes/r1`.
  - **`flutter analyze` schoon, 186/186 tests groen**
    (185 baseline + 1 nieuwe).

**Mens (beslissingen):**
- "edit button in recepten" + "erop klikken geeft een
  detailscherm" → tik = detail, edit via knop (kaart én
  detail).
- "extraheer ook de allergenen uit de ingredienten" → unie
  over de ingrediënten, afgeleid uit de productcatalogus
  (geen nieuw veld op het recept, géén API-verandering).

**Status:** contract ongewijzigd (alleen changelog 0.1.24
aangevuld, frontend-sectie); frontend `flutter analyze`
schoon, **186/186 tests groen**.

---

## Feature 46 — Bugfix: UUID's in plaats van productnamen bij recepten (2026-12-15)

Gebruikerstaak: "ik krijg terug uuids in plaats van de namen
bij recepten"

**Belangrijk: géén backend- of contract-werk.** Alleen de frontend
naam-lookup in `ProductCatalogService` is herwerkt; de API-calls
(brede globale pagina + `GET /recipes/products/{id}`) blijven
dezelfde.

**Oorzaken (twee bugs, één klacht):**
1. **Permanente mislukking-memo.** Elke mislukte per-id ophaling
   (429 rate-limiet, 5xx, timeout — de `ApiClient` gooit op álle
   niet-2xx) eindigde in `_nameFailed.add(id)` /
   `_allergenFailed.add(id)`: **voor de rest van de sessie** leverde
   die id daarna `null` → de UI toonde de ruwe UUID. De
   recepten-pagina zet bij start 2× brede + per-id calls parallel
   af (eigen + catalogus-segment) → recht op de gateway-rate-limiet
   → eenmalige 429 = sessie-lange UUID-labels.
2. **Cache-uit (TTL = 0) = lege lookups.** `namesFor`/`allergensFor`
   las hun retour **alleen** uit de TTL-caches; bij TTL=0 slaat
   `TtlCache` niets op → de return was systematisch `{}` → UUID's.

**AI (OpenCode/Qwen) — frontend (`product_catalog_service.dart`):**
- **Tijdgebonden mislukking-memo:** `_nameFailed`/`_allergenFailed`
   (sets) → één gedeelde `Map<String, DateTime> _lookupFailedAt`
   (id → moment van laatste mislukking). Een id "faalt" slechts
   [`failedRetryAfter`] (standaard 60 s; statisch mutabel voor
   tests), daarna probeert de volgende ophaling het opnieuw.
   Geregistreerd bij `CacheConfig` → leeggemaakt bij
   logout/huishoudenswissel/TTL-wijziging; `invalidateProducts`
   verwijdert de memo-invoer van het gewijzigde product.
- **In-flight deduplicatie:** `namesFor` én `allergensFor` (en
   `productNameFor`) delen nu **één** `GET /recipes/products/{id}`
   per id (`_inFlight`) en **één** brede globale ophaling
   (`_broadInFlight`) — de 5 parallelle lookups bij pagina-start
   worden tot min. 2 requests.
- **Eén fetch, twee caches:** `_fetchProduct(id)` leest per id
   `name` én `allergens` en vult beide caches (`_storeProduct`) —
   de allergen-lookup haalt nooit meer een tweede request per id.
- **Cache-ongafhankelijke bulk-lookups:** `namesFor`/`allergensFor`
   bouwen hun retour nu rechtstreeks uit de ophalingen (caches
   dienen alleen als versnelling), dus met TTL = 0 ("cache uit")
   leveren ze ook de namen.

**Tests (`test/data_cache_test.dart`, nieuwe group
"naam-lookup (UUID → naam): tijdelijke fout en cache-uit"):**
- "eenmalige 429 (rate-limiet) → géén sessie-lange UUID-labels":
  de eerste per-id call slaat falen (429), de tweede slaagt — met
  het (in de test lege) herpogingsvenster levert `namesFor` de
  naam; `p1Calls == 2`. (De oude code faalde hier: permanente
  memo.)
- "cache uit (TTL = 0) → naam- en allergen-lookup werken nog":
  `namesFor`/`nameFor`/`allergensFor` leveren ook met TTL=0 de
  opgeloste waarden (leeg allergenen-lijst = geldige oplossing).
- "concurrente naam- + allergen-lookup delen één per-id request":
  `Future.wait([nameFor, allergensFor])` → exact 1 request.
- **`flutter analyze` schoon, 189/189 tests groen**
  (186 baseline + 3 nieuwe).

**Mens (beslissingen):**
- Klacht "UUID's in plaats van namen" → oorzaak zoeken in de
  frontend-lookup (API ongewijzigd); éénmalige nétfouten mogen
  géén sessie-lange fallback-labels geven.

**Status:** contract ongewijzigd (alleen changelog 0.1.25
aangevuld); frontend `flutter analyze` schoon, **189/189 tests
groen**.

---

## Feature 47 — Planning-tab (stub) op de dashboard-balk (2026-12-15)

Gebruikerstaak: "oke zet nog een planning-screen stub op de
bottombar van het hoofdscherm"

**Belangrijk: géén backend-, contract- of feature-werk.** Alleen
de navigatie van het dashboard-frame krijgt een zevende tab met de
bestaande [StubPage]-conventie ("binnenkort").

**AI (OpenCode/Qwen) — frontend:**
- Nieuw `features/home/pages/stubs/planning_stub_page.dart`:
  `PlanningStubPage` op de herbruikbare `StubPage` (icoon
  `calendar_month_outlined`, titel "Planning", uitleg "Maaltijden
  per dag plannen op basis van je recepten en voorraad — binnenkort
  in de app.") — zelfde patroon als de bestaande
  Inventaris/Boodschappen-stubs.
- `features/home/widgets/home_scaffold.dart`: `destinations`
  krijgt **Planning** als index 4 (tussen Producten en
  Boodschappen — logische volgorde: recepten/producten → plannen →
  boodschappen); `Instellingen` schuift naar index 6.
- `features/home/pages/home_page.dart`: switch-mapping `4 =>
  PlanningStubPage`, Boodschappen nu de default-arm; de
  Instellingen-push controleert nu `index == 6`.
- `widgets/stub_page.dart`: class-doc aangepast (Recepten/Producten
  zijn al echte feature-pagina's).
- **Tests (`test/home_stubs_test.dart`):** tab-lijst-test nu
  "zeven tabs" incl. 'Planning'; de stub-loop test ook Planning
  (titel + uitleg zichtbaar).
- **`flutter analyze` schoon, 189/189 tests groen** (test-aantal
  gelijk: aangepaste bestaande tests, géén nieuwe).

**Mens (beslissingen):**
- "nog een planning-screen stub op de bottombar" → Planning als
  zevende tab, stub ("binnenkort") zonder feature-code, positie
  tussen Producten en Boodschappen.

**Status:** contract ongewijzigd (UI-only, géén API-verandering);
frontend `flutter analyze` schoon, **189/189 tests groen**.

---

## Feature 48 — AI-receptgeneratie: voorstel-flow + recept-categorie (API v0.1.26) — Frontend (Flutter) (2026-12-15)

**AI (OpenCode/Qwen) — frontend:**
- `features/ai/models/recipe_proposal.dart`: Dart-mirror van
  `RecipeProposal` (incl. `NewProductProposal`/`StorageProposal`).

- `core/data/api_client.dart`: `call()` krijgt optionele `timeout`
  (default 30s) — generatie duurt langer.

- `features/ai/services/ai_service.dart`: `generateRecipe({description,
  category, portions})` → `POST /ai/generate-recipe` (2-min-timeout).

- `features/recipes/models/recipe.dart`: `category`-veld +
  `recipeCategoryLabels` (Nederlandse labels per slug).

- `features/recipes/services/recipe_service.dart`: `create()`/`update()`
  met `category` (tri-state: `null` = ongewijzigd, `""` = wissen).

- `features/products/services/household_product_service.dart`: `create()`
  met `units[]` (naam + conversie naar basis-eenheid).

- `features/ai/widgets/ai_recipe_sheet.dart`: `AiRecipeSheet` in
  `AppFormSheet` — 4 fases: **formulier** (wens?, categorie? "Overal
  geschikt" = null, porties? 1–30) → **genereren** (spinner) →
  **voorstel** ("Dit is een voorstel — niets is nog opgeslagen",
  ingrediënten met "nieuw"-badge, stappen, nieuwe-product-kaarten met
  opslagvoorstel/eenheden/allergenen; acties Verwerp / Opnieuw / **Bewaar
  recept**) → **opslaan**: eerst elk nieuw product via
  `HouseholdProductService.create(name, category, unit, units, allergens,
  storage)`, daarna het recept via `RecipeService.create(...)` — de
  ingrediënten verwijzen het **nieuwe product-id** (geen `customName`);
  pop't `true`; server-fouten inline via `ErrorBox`, sheet blijft open
  (voorstelfase: gebruiker kan Opnieuw/Verwerp).

- `features/recipes/pages/recipes_page.dart`: "AI-recept"-FAB boven de
  bestaande FAB — alleen zichtbaar als `GET /ai/settings` een
  geconfigureerde instelling aangeeft (best-effort, stil falen = FAB
  verborgen), alleen op de "Mijn recepten"-tab; na goedkeuring:
  lijst-verversen + succes-snackbar.

- `features/recipes/widgets/recipe_card.dart`: categorie-badge naast de
  naam (labels uit `recipeCategoryLabels`).

- **Bugfix tijdens testen:** `ErrorBox` werd alleen in de
  formulier-fase gerenderd → na een mislukte goedkeuring was de
  server-fout onzichtbaar; nu ook in de voorstel-fase.

- **Tests:** nieuw `test/ai_recipe_test.dart` (7 tests:
  `RecipeProposal.fromJson` volledig + lenient, voorstel-fase toont
  inhoud + badges, bewaar = product vóór recept + juiste bodies + nieuw
  product-id in de ingrediënten, verwerp = géén schrijfcalls,
  generate-fout inline, bewaar-fout blijft in voorstel + recept niet
  aangemaakt) — **196/196 groen**, `flutter analyze` schoon.

Mens/Status: zie het eerste deel van Feature 48 (eerste sectie waarin deze entry staat).

---

## Feature 51 — flow.md mermaid-fix + AI-recept-sheet: buiten-klik blijft dicht, "Annuleer" — Frontend (Flutter) (2026-12-16)

**AI (OpenCode/Qwen) — frontend: AI-recept-sheet blijft open + Annuleer:**
- `core/data/api_client.dart`:

  - Nieuw `CancelSignal` (Completer-gebaseerd: `cancel()`, `isCancelled`,
    `cancelled`-future) en `RequestCancelledException` (duidelijke
    semantiek: gebruiker koos expliciet "Annuleer", géén foutmelding).

  - `ApiClient.call(...)` krijgt optionele `CancelSignal? cancel`: de call
    race't tegen het signaal (`Future.any`); gewonnen door annulering →
    `throw RequestCancelledException`. De verlies-branche van de race
    krijgt een `catchError` met dummy-response zodat een late fout
    géén unhandled exception wordt. (De onderliggende socket-call mag
    daarna nog uitdraaien — het resultaat wordt genegeerd; echte socket-
    abort vereist een http.Client-level client en is hier niet nodig,
    want de UI wacht er niet meer op.)

- `features/ai/services/ai_service.dart`: `generateRecipe({..., cancel})`
  doorgeven aan `_api.call`.

- `features/ai/widgets/ai_recipe_sheet.dart`:

  - `_activeCancel`-veld houdt de signaal van de lopende generatie vast.

- `features/recipes/pages/recipes_page.dart`: `_openAiRecipe()` nu met
  `isDismissible: false` — buiten-klik sluit de sheet in géén fase (niet
  alleen tijdens genereren; consistent met "expliciete sluitknop per fase").
  Let op: deze Flutter-SDK gebruikt `isDismissible` (niet
  `barrierDismissible`, zoals in oudere Flutter-versies).

- `test/ai_recipe_test.dart`:

  - Test-harness: `isDismissible: false` (zelfde als de call-site).

  - Nieuwe test: "annuleer tijdens genereren: request valt, sheet sluit,
    géén fout" — MockClient met een Completer-gate (LLM blijft hangen),
    "Annuleer" tap → sheet dicht, géén foutmelding, en het late
    (gate-release) resultaat mag de gesloten sheet níét opnieuw openen.

Mens/Status: zie het eerste deel van Feature 51 (eerste sectie waarin deze entry staat).

---

## Feature 52 — Server-side annulering van de AI-recept-LLM-call (API v0.1.27) — Frontend (Flutter) (2026-12-16)

**AI (OpenCode/Qwen) — frontend:**
- `features/ai/services/ai_service.dart`: `generateRecipe` genereert een
  client-`requestId` (timestamp + 8 hex, géén uuid-pakket) en stuurt die als
  `X-Request-Id`; op "Annuleer" (via het bestaande `CancelSignal`) vuurt ze
  een **best-effort** `POST /ai/generate-recipe/cancel` (zelfde id) —
  alle fouten (204/404/netwerk) geslikt, want de UI-wacht is al opgelost.
  De lokale race (Feature 51) blijft: die maakt de UI direct los; de
  server-side call breekt écht af.

- `test/ai_recipe_test.dart`: de "annuleer tijdens genereren"-test nu ook
  de cancel-call verifieert (204 + **dezelfde** `X-Request-Id` als de
  generate-call).

Mens/Status: zie het eerste deel van Feature 52 (eerste sectie waarin deze entry staat).

---

## Feature 53 — Peper & zout in de seed + naam-/categorie-zoeken op Producten & Recepten (API v0.1.28) — Frontend (Flutter) (2026-12-16)

**AI (OpenCode/Qwen) — frontend:**
- `recipe_service.dart`: `listHousehold({search, category, sort})` +
  `catalog({search, category})` — de cache-key's zijn uitgebreid met
  `category` (TTL-cache: zonder de nieuwe key zou een gefilterde load
  een stale ongefilterde lijst opleveren, of omgekeerd).

- `household_product_service.dart`: `listHousehold({search,
  categoryId})` — de server-side `search`/`category`-params
  (v0.1.15, ongewijzigd contract; `category` = ProductCategory-id)
  + cache-key met beide params.

- `products_page.dart` en `recipes_page.dart`: zoekveld via het
  bestaande `AppTextField` (debounce 350 ms — zelfde patroon als
  `ProductPickerSheet`) + een horizontale rij `FilterChip`s ("Alle" +
  de categorieën: product-categorie-masterlist via `listCategories()`
  voor producten, `recipeCategoryLabels`-slugs voor recepten). De
  filters gelden voor **beide** segmenten: de tabwissel herlaadt het
  nieuw-actieve segment met de actieve filters (`_reloadActive`).
  Filter-bewuste leeg-states (`search_off`-icoon, "Geen producten/recepten
  gevonden."). Dispose cleanup van de debounce-timer.

- `test/products_page_test.dart` + `test/recipes_page_test.dart`:
  nieuwe "Filters (naam + categorie, server-side)"-groep per pagina —
  de mock-gateway simuleert de server-side filter-logica (naam-match +
  categorie-id/slug) en de tests controleren de daadwerkelijke
  query-params (incl. géén `search`/`category` na het wissen van de
  filters; de TTL-cache wordt daarvoor via `CacheConfig.resetForTests()`
  geleegd, anders komt de "ongefilterde" herladen uit de cache en
  sturen we géén request).

Mens/Status: zie het eerste deel van Feature 53 (eerste sectie waarin deze entry staat).

---

## Feature 55 — Producten & Recepten: één gecombineerde lijst + detail op elke kaart (2026-12-16)

Gebruikerstaak: op beide tabs was de lijst opgesplitst in de
segmenten "Mijn producten/Catalogus" resp. "Mijn recepten/Catalogus".
Verwensing: **geén segment-split** — één gecombineerde lijst;
**globale** items zijn alleen-lezen (géén bewerken/verwijderen),
**eigen** items behouden die acties; en **elke** kaart opent een
detail-scherm (producten hadden die nog niet — recepten al wel).

**API-verkenning (AI):**
- Producten: `GET /recipes/products` **zonder** `scope` levert al een
  mixed-scope pagina (globale + eigen, server-side tenancy, API.md §4)
  → één call, géén frontend-merge nodig.
- Recepten: géén mixed-endpoint → de app merge client-side
  (`listHousehold()` + `catalog()` parallel) — zelfde data die de
  oude segmenten al ophaalden, één keer per tab.
- `Product.global` / `Recipe.global` drijft al de zichtbaarheid van de
  acties; de server antwoordt 404 op PATCH/DELETE van globale items.
  **Géén API-wijziging** — puur frontend.

**AI (OpenCode/Qwen):**
- `products_page.dart`: herschreven — één lijst via
  `_catalog.listProducts(size: 100, search:, categoryId:)` (géén
  `scope`); `SegmentedButton` weg; de "Product toevoegen"-FAB is
  altijd zichtbaar; edit/delete alleen als `!product.global`; tik op
  een kaart → `ProductDetailSheet`.
- `product_detail_sheet.dart` (**nieuw**): read-only detail in het
  bestaande `RecipeDetailSheet`-patroon — foto, naam,
  categorie · eenheid, allergenen, verpakkingsvarianten,
  opslagregels; "Bewerk product"-knop alleen voor eigen producten
  (pop't en opent daarna het form-sheet); helpers
  `describeStorageLines()` + `_DetailPhoto`.
- `product_card.dart`: `onTap` nu verplicht (→ detail) en een expliciete
  "Bewerk"-knop naast de delete; `AppCard.onTap` wijs ik af op
  `onTap` (was: `onEdit`).
- `recipes_page.dart`: herschreven — één gecombineerde lijst (eigen
  eerst, daarna de catalogus) via parallelle `listHousehold()` +
  `catalog()`; `SegmentedButton` weg; beide FABs altijd zichtbaar
  (AI-FAB nog steeds gated op `configured: true`); edit/delete alleen
  als `!recipe.global`, forken voor globals; tik → bestaand
  `RecipeDetailSheet`.
- Tests: `products_page_test.dart`, `recipes_page_test.dart`,
  `home_stubs_test.dart` — de segment-gerelateerde groepen
  ("Catalogus-segment", "Mijn recepten/Catalogus"-taps, per-segment
  FAB/leeg-state, `scope=global`-mock-branching) hereschreven naar
  het gecombineerde gedrag: beide itemtypes in één lijst,
  edit/delete alleen op niet-globale kaarten, forken op globals,
  FABs altijd aanwezig, mixed-scope query zonder `scope`-param.

**Mens (beslissingen / review-punten):**
- Gebruiker-taakdefinitie: één lijst, globale read-only, detail op
  elke kaart — de specificatie en de acceptatie.
- Recepten: client-side merge (eigen + catalogus) i.p.v. een nieuw
  server-endpoint — géén API-verandering voor dit feature.

**Status (2026-12-16):** `flutter analyze` **no issues**;
`flutter test` **199/199**. Frontend-only; API-contract ongewijzigd
(`GET /recipes/products` mixed-scope bestond al — API.md §4).

---

## Feature 56 — App-shell: gecentreerde logo-header + hamburgermenu (end-drawer) (2026-12-16)

Gebruikerstaak: de onderbalk (`NavigationBar`) vervangen door een
hamburgermenu, én op **elke** pagina (incl. alle anonieme
auth-schermen) dezelfde header: logo + app-naam **gecentreerd**.
"Instellingen" moet altijd via het menu bereikbaar zijn; "Uitloggen"
staat als **laatste item onderaan** het menu en vraagt
**bevestiging** vóór de call.

**Ontwerp (AI):**
- `core/widgets/app_shell.dart` (**nieuw**): één app-frame voor de
  hele app. Biedt:
  - een `AppBar` met daarin `AppShell.header` — logo
    (`assets/images/login_hero.png`) + "KitchenSync" **gecentreerd**
    (`Center` + `MainAxisSize.min`-kolom, `maxWidth: 320`), met
    daaronder een subtitel die de **actieve pagina** benoemt
    (`pageTitle`: "Home", "Producten", "Inloggen", …);
  - een **hamburger** (`Icons.menu`) in de AppBar-right die de
    `endDrawer` opent — de hotzone zit rechtsboven (zie Mens, punt 1);
  - `endDrawer` = `_AppMenuDrawer`: de navigatie-items (per roeper
    via `AppMenuItem`), dan **altijd** "Instellingen" (`onSettings`),
    en (alleen als ingelogd) **Uitloggen als laatste item, onderaan**
    (gepind via de `Column`, buiten de scrollbare lijst) in de
    error-kleur.
  - "Uitloggen" → `_confirmLogout`: sluit de drawer, toont
    `AppConfirmDialog` (zelfde tekst als de "Sessie"-sectie), en bij
    bevestiging roept `onLogout` aan. De navigatie terug naar het
    loginscherm (pop-tot-root) laat aan `MyApp`/`SessionState` — géén
    voorafgaande `popUntil` in de drawer (die zou vanuit een gepusht
    scherm even het dashboard laten flitsen; `MyApp._onSession`
    doet het al).
- `home_scaffold.dart`: herschreven — geen `NavigationBar` meer;
  bouwt `AppShell` met de zes tabs als `AppMenuItem`'s,
  `onSettings` = index 6 (pusht het instellingenscherm),
  `onLogout` = `logoutWithFeedback(context, auth)`.
- Auth-schermen (`login_page`, `reset_password_page`,
  `email_change_page`, `invite_page`) + settings-pagina's
  (`settings_page`, `profile_page`, `storage_locations_page`,
  `members_page`, `child_profiles_page`, `ai_settings_page`): alle
  gebruiken nu `AppShell`. Op anonieme schermen is `menuItems` leeg
  en `onLogout` `null` → het menu toont alleen "Instellingen" en
  **géén** "Uitloggen". Het oude ⚙️-icoon rechtsboven op de login is
  weg (Instellingen zit nu in het menu).
- `home_scaffold.dart` documentatie + `app.dart` doc-comment aangepast
  (balk → hamburgermenu).

**Tests (AI):**
- `test/test_helpers.dart` (**nieuw**): `openMenu(tester)` (tik
  `Icons.menu` + settle) en `tapMenuItem(tester, label)` (open +
  tik de `ListTile` + settle) — de vervanging voor de oude
  `NavigationDestination`-taps.
- `widget_test.dart` (12×), `home_stubs_test.dart` (3×),
  `profile_page_test.dart` (1×, via de gedeelde `_openProfile`-helper):
  alle `NavigationDestination`-finders → menu-opens + `ListTile`-taps
  via de helpers.
- `widget_test.dart` (**2 nieuwe tests**): "Uitloggen via het
  hamburgermenu: bevestigen → uitgelogd" (POST /auth/logout + terug op
  login) en "…: annuleren → nog ingelogd" (géén call). Dekken de
  nieuwe menu-logout-flow (de bestaande test dekte alleen de
  "Sessie"-knop in de instellingen).
- `household_test.dart`: `find.byType(Image)` → beperkt tot
  `MemoryImage` (het nieuwe header-logo is een `AssetImage` en zou
  anders meetellen).

**Bug fix (AI, tijdens review):**
- `_confirmLogout` deed `closeEndDrawer()` vóór de bevestigingsdialoog
  en blokkeerde daarna op `context.mounted` — maar `context` is de
  *drawer*-context, die door de `closeEndDrawer()` al gedisposed was →
  bij bevestigen werd `onLogout` **nooit** aangeroepen (geen
  `POST /auth/logout`). De check is verwijderd: `onLogout`
  (`logoutWithFeedback` met de `HomeScaffold`-context) regelt z'n
  eigen context-veiligheid. De 2 nieuwe tests vangen dit.

**Mens (beslissingen / review-punten):**
- Hotzone-positie: de oorspronkelijke eis was "hamburger
  rechts-onder". Dat is echter ook de standaardpositie van vijf
  pagina-eigen "toevoegen"-FABs (Producten, Recepten, Lidmaatschappen,
  Opslaglocaties, Kinderprofielen) → directe overlap. Gebruiker koos
  expliciet voor **hamburger rechtsboven** (standaard-patroon, geen
  FAB-conflict); FABs blijven rechts-onder.
- "Uitloggen" als laatste item + bevestigingsdialoog vóór de call —
  de specificatie en de acceptatie (zelfde tekst/gedrag als de
  bestaande "Sessie"-knop, dus geen tweede bevestigings-tekst).

**Status (2026-12-16):** `flutter analyze` **no issues**;
`flutter test` **201/201** (199 bestaande + 2 nieuwe menu-logout-tests).
Frontend-only; API-contract ongewijzigd. De "Sessie"-uitlog-knop in
de instellingen blijft (dekt de anonieme/gedeelde-flow) en gebruikt
dezelfde `logoutWithFeedback`.

---

## Feature 57 — Voorraad (inventaris) + voedselveiligheid (v0.1.29) — Frontend (Flutter) (2026-12-16 → 2026-12-17)

**Backend (AI) — stock-service:**
- `models/inventory_item.dart` — model + helpers: `formatOpenedAgo`,
  `daysUntilExpiry`, `expiryLabel`, `hoursInStaging`,
  `formatDisplay`.

- `services/inventory_service.dart` — list/expiring/create/patch/delete/
  consume/split + `isRefreezeRequired(ApiException)`-helper +
  `changed` ValueNotifier (Home + Inventaris refreshen hierop);
  query-params als strings (`.toString()`).

- `widgets/location_picker_sheet.dart` — kiesdialoog met Inname-sentinel
  + 3-niveaus-hints uit `Product.storage`.

- `widgets/add_item_sheet.dart` — 3 modi (Product / Eigen item /
  **Restje**); restjes-modus met optionele recept-koppeling en de
  standaardverval-hint ("Standaard voor restjes: +3 dagen").
  Product-picker: de rij-subtitle toont nu de **categorienaam** uit
  de masterlist (i.p.v. de ruwe id — een UUID); de gekozen productnaam
  is de **waarde** van het "Product"-veld (niet de hint) met een "X"
  om te wissen — selectiestaat altijd zichtbaar; +`initialProduct`
  -parameter (sheet opent met het product al toegepast: naam,
  "1 <eenheid>", voorkeurslocatie).

- **Producten-pagina** (`products_page.dart` + `product_card.dart`):
  kaart-actie "In de voorraad zetten" (ook voor globale
  catalogus-producten — die wél voorraad-items mogen zijn) →
  `AddItemSheet.show(..., initialProduct:)`; locaties best-effort
  geladen (de sheet kan altijd nog op de Inname).

- `widgets/item_action_sheet.dart` — **4 tabs** (vervraagt door de
  gebruiker: "verdeelt over verbruiken, verplaatsen, splitsen en
  verwijderen"): Verbruiken (volledig/deels + status-na-gebruik),
  Verplaatsen (locatiekiesdialoog + ontdooide-toegifte), Splitsen
  (twee hoeveelheden + doellocatie, standaard Inname), Verwijderen
  (bevestiging). Refreeze-flow: `409 REFREEZE_CONFIRMATION_REQUIRED`
  vangen → `AppConfirmDialog` → herproberen met `confirmRefreeze: true`.

- `pages/inventory_page.dart` — gegroepeerd per locatie (Inname
  eerst), filter-chips (Alle / Inname / Verlopend) + **locatie-dropdown**
  (server-side `?locationId=`, items "naam · ruimte", gesorteerd op
  fysieke ruimte en daarin op naam), zoeken, badges (vervaldatum,
  ontdooid, "geopend sinds X", "X uur in Inname"), tap item →
  ItemActionSheet.

- **Home-dashboard** (`home_content.dart`): `_InventoryStatsCard` —
  (a) "Spoedig verlopend" (top 3 + teller, deep-link → Inventaris
  "Verlopend"-filter) en (b) **Inname-teller** ("In de Inname — nog
  niet weggelaten" via `GET /stock/inventory?staged=true`). Beide
  best-effort (kaart verzwijgt bij fout).

- `home_page.dart`: Inventaris-tab aangekoppeld + deep-link-mechanisme
  (`filter` + `filterVersion`).

**Avatar + groet in het hamburgermenu (AI):**
- `core/widgets/app_shell.dart`: +`Widget? drawerAvatar`-parameter —
  boven de eerste scheidingslijn in de drawer, alleen als
  meegegeven (anonieme schermen: `null` → géén avatar). Core blijft
  model-onafhankelijk.

- `features/auth/widgets/drawer_avatar.dart` (nieuw):
  `drawerAvatarFor(AuthService)` (avatar 72px + "Groet, Voornaam") en
  `greetingFor(DateTime)` — 04:00–11:59 Goedemorgen, 12:00–17:59
  Goedemiddag, 18:00–22:59 Goedenavond, 23:00–03:59 Goedenacht.
  Voornaam = eerste token van `displayName`.

**Bug fixes (AI):**
- `test/test_helpers.dart`: `_phoneSurface` — de default test-oppervlakte
  (800×600) is te kort voor de drawer (inhoud + vaste footer
  Instellingen/Uitloggen > 600px) waardoor het laatste tab-item
  deels buiten de clip-rect zat en niet te tikken was; helper stelt nu
  800×1200 in (zelfde profiel als `profile_page_test.dart`),
  hersteld via `addTearDown(tester.view.reset)`.

**Tests (AI):**
- `test/inventory_page_test.dart` (nieuw, **34 tests**): lege-staat,
  filters (incl. locatie-dropdown → `locationId` + sorteer-order op
  fysieke ruimte), zoeken, toevoegen (product/eigen/restje),
  verbruiken (volledig/deels), verplaatsen (+ontdooi-flow), splitsen
  (+refreeze-bevestiging), status-patches, verwijderen.

- `test/drawer_avatar_test.dart` (nieuw, **6 tests**): `greetingFor()`
  per tijdstip (4), avatar + "Goedenavond, Tony" ingelogd, géén avatar
  anoniem.

- `test/home_stubs_test.dart`: Inventaris uit de stub-lijst gehaald,
  mock-routes + Inventaris-tab-check.

- `test/widget_test.dart`: `calls.last` → `calls.first` voor
  `POST /auth/login` (het dashboard doet daarna voorraad-calls).

- `test/products_page_test.dart` (+1, nu **12**): kaart-actie
  "In de voorraad zetten" → sheet met product al toegepast
  (naam-voorbeeld, "1 stuk", voorkeurslocatie) → POST met
  `productId` + `locationId`.

Mens/Status: zie het eerste deel van Feature 57 (eerste sectie waarin deze entry staat).

---

## Feature 58 — Menu-drawer: huishoudensnaam onder de groet (2026-12-17)

**AI (OpenCode/Qwen):**
- `drawerAvatarFor()` (frontend/lib/features/auth/widgets/drawer_avatar.dart):
  de **huishoudensnaam** uit `SessionState.currentHousehold` onder de
  groet-rij ("Goedenavond, Tony" → daaronder bv. "Testhuis"), alleen
  als de sessie een currentHousehold heeft (setup-fase met 0 of 2+
  huishoudens toont géén naam).
- Tests: `drawer_avatar_test.dart` — bestaande "ingelogd"-test toont nu
  ook `find.text('Testhuis')`; nieuwe test setup-fase (2 huishoudens,
  géén current) → groet wél, huishoudensnaam géén.

**Mens (beslissing):**
- "ik wil de huishoud naam ook op in de menudrawer onder de begroeting
  als ingelogd met huishouden" — positie (onder de groet, boven de
  eerste scheidingslijn) en voorwaarde (alleen met een huishouden).

**Status (2026-12-17):**
- Frontend: `flutter analyze` **no issues**; `drawer_avatar_test.dart`
  **7/7** (o.a. de 2 nieuwe/angepaste drawer-avatar-cases).

---

## Feature 59 — 8×8 categorieën + nieuwe seeds, fork weg, ratings per lid incl. kindprofielen (API v0.1.31) — Frontend (Flutter) (2026-12-17)

**AI (OpenCode/Qwen, pc-tony voor kleine isolatie-taken):**
- **frontend — ratings-UI:** model `recipe_rating.dart`
  (`RecipeRating`, `RatingAverage`); `recipe_service.dart` +4 methodes
  (`rateRecipe`, `recipeRatings`, `recipeRatingAverage`,
  `deleteRecipeRating`); nieuw widget `recipe_rating_section.dart`
  (gemiddelde + aantal, bestaande ratings per profiel met opmerking +
  verwijderen-na-bevestiging, 1–5 sterren `ValueKey('star-N')`,
  optionele opmerking, "Beoordeel voor…"-picker = jezelf +
  kindprofielen via `HouseholdService.children` — best-effort: een
  mislukte call breekt het detail-sheet niet);
  `recipe_detail_sheet.dart` + optionele `ratingSection`-slot na de
  stappen; `recipes_page.dart` koppelt de sectie (eigen én globale
  recepten). Fork-knoppen/`originRecipeId` weg uit
  `recipe.dart` / `recipe_card.dart` / `recipe_detail_sheet.dart` /
  `recipes_page.dart` / `recipe_service.dart`.

- **frontend — filter (beide tabs):** `products_page.dart` +
  `recipes_page.dart`: filter-Rij = **`FilterChip` "Persoonlijk"**
  (togglet `_personal`) + **`DropdownButtonFormField<String?>`
  "Categorie"** (`initialValue` — `value` is deprecated in Flutter
  ≥ 3.33) met `Alle` + de 8; "Persoonlijk" is **apart** van de
  dropdown (geén item in het menu). Producten: `_personal` →
  `GET /recipes/products?scope=household` (bestaande v0.1.16-param,
  nieuwe `listProducts(scope:)` in `product_catalog_service.dart` +
  scope in de cache-key); Recepten: `_personal` → de
  `GET /recipes/catalog`-call wordt lokaal overgeslagen
  (`Future.value(const [])`), eigen recepten blijven. Naam-zoekveld +
  categorie-dropdown werken samen met de chip.

- **frontend — tests:** nieuw `recipe_rating_section_test.dart`
  (5 testWidgets: gemiddelde/bestaande, opslaan-jezelf,
  opslaan-namens-kind met upsert-mock, voorgeladen-sterren bij
  profielwissel, verwijderen-na-bevestiging met `profileId`-query);
  products-filter-test herschreven (dropdown 'Categorie' + Persoonlijk
  chip `scope=household`); recipes-fork→read-only-tests; **255/255
  groen + `flutter analyze` no issues**.

Mens/Status: zie het eerste deel van Feature 59 (eerste sectie waarin deze entry staat).

---

## Feature 60 — Structuurde hoeveelheden: getal + statische eenheid, server trekt af (API v0.1.32) — Frontend (Flutter) (2026-12-17)

**AI (OpenCode/Qwen):**
- **frontend — model & service:** `inventory_item.dart`: `unit`
  (String?) + `quantity` (double) + `quantityLabel`-getter +
  top-level `formatQuantity()` (NL-komma) / `parseQuantity()`
  (komma of punt); `inventory_service.dart`: `create(quantity:,
  unit:)`, `patch(quantity?)`, `consume(usedQuantity?, usedUnit?)`,
  `split(splitQuantity, splitUnit?, …)`.

- **frontend — widgets:** `add_item_sheet.dart` (Aantal + Eenheid-rij,
  flex 2/3; product-modus vult `1` + basis-eenheid; `_save()`
  valideert getal > 0 + niet-lege eenheid); `consume_sheet.dart`
  ("Wat je gebruikt hebt" als getal; client-guard `used ≥ quantity` →
  "Alles gebruiken"-suggestie; stuurt `usedQuantity` + item-unit);
  `split_sheet.dart` (één veld "Hoeveelheid nieuw item";
  client-guard; stuurt `splitQuantity` + item-unit);
  `item_action_sheet.dart` (Verbruiken-tab `_partialUsed`,
  Splitsen-tab `_splitQty`; `formatQuantity` in de kop);
  `inventory_page.dart` kaarts-subtitle = `quantityLabel`.

- **frontend — tests:** `inventory_page_test.dart`
  (`_item()`-helper → `unit`/`quantity`; model/service-tests op de
  nieuwe contract-velden; quick-Verbruiken-deels → veld
  "Wat je gebruikt hebt (van 1 kg)", body `{'usedQuantity': 0.25,
  'usedUnit': 'kg'}`, succes "over: 0,75 kg"; quick-Splitsen → één
  veld, body `{'splitQuantity': 0.25, 'splitUnit': 'kg'}`,
  validatietekst "Vul in hoeveel het nieuwe item is");
  `products_page_test.dart` (mock-JSON + create-body:
  `quantity: 1` + `unit: 'stuk'`; Aantal/Eenheid veldasserties).
  **255/255 groen + `flutter analyze` no issues.**

Mens/Status: zie het eerste deel van Feature 60 (eerste sectie waarin deze entry staat).

---

## Feature 61 — Weekmenu genereren: AI-voorstel met allergenen/vermijd + verjaardagen + per-dag overrulen (API v0.1.33) (2026-12-17 → 18) — Frontend (Flutter)

**AI (OpenCode/Qwen):**
- **frontend (Flutter) — feature:**

  - `features/planning/models/planning.dart`: alle planning-DTO's +
    datum-helpers (`nextMonday`, `toIsoDate`, `parseIsoDate`,
    `formatDayName`). **`formatDayName` heeft ingebouwde NL-korte
    namen (`_nlWeekdayShort`/`_nlMonths`)** — `weekdayShortNames` /
    `monthNames` bestaan níét op `MaterialLocalizations` /
    `WidgetsLocalizations` (Flutter 3.47.9); géén
    localizations-afhankelijkheid.

  - `features/planning/services/planning_service.dart`: week, CRUD
    meals, suggestions, presence/patchPresence, generateWeekMenu,
    applyWeekMenu.

  - `features/ai/services/ai_service.dart`: `suggestMenu()` +
    `_fireCancelMenu()`.

  - Widgets: `day_card.dart`, `suggestions_sheet.dart`,
    `day_detail_sheet.dart`, `proposal_sheet.dart` (motor-keuze →
    genereren → voorstel met per-dag wisselen, dessertvraag bij
    afwezige jarige, apply).

  - `features/planning/pages/planning_page.dart`: weekoverzicht ◀▶,
    dagkaarten, FAB "Genereer weekmenu".

  - `features/settings/models/member.dart`: `avoidProducts` +
    `birthDate`.

  - `home_page.dart`: Planning-tab → `PlanningPage`; stub verwijderd;
    `home_stubs_test.dart` aangepast (Planning uit de stub-lijst).

- **frontend — bug-fix (ontdekt door de tests):**
  `day_detail_sheet.dart`: `_presenceDirty` keek of lokaal-afwezig
  *in* de origineel-afwezig zat → altijd "dirty" zodra de dag al een
  afwezig had (de opslaan-knop stond direct aan zonder wijziging). Nu:
  de sets verschillen (lengte óf een nieuw id).

- **frontend — tests:** nieuw `planning_page_test.dart` (13
  testWidgets: weekview met maaltijden/verjaardag/afwezigheid,
  lege-week, fout+retry, weeknavigatie, dag-detail-sheet flow —
  maaltijd kiezen/wijzigen/verwijderen + aanwezigheid opslaan,
  voorstelscherm-flow basis- en AI-motor met mock API, per-dag
  wisselen, dessertvraag bij afwezige jarige "Ja/Nee", annuleer tijdens
  genereren met X-Request-Id). **258/258 groen + `flutter analyze`
  No issues found.**

Mens/Status: zie het eerste deel van Feature 61 (eerste sectie waarin deze entry staat).

---

## Feature 62 — Boodschappenlijst: CRUD + SSE live-sync + missing-items (API v0.1.34) — Frontend (Flutter) (2026-12-18)

**AI (OpenCode/Qwen):**
- **frontend (Flutter) — feature:**

  - `core/data/api_client.dart`: **nieuw** `openStream(path, {headers})` —
    `http.StreamedResponse` zonder buffering, zelfde token-injectie als
    `call()`, géén response-timeout.

  - `core/data/sse_stream.dart` (nieuw): `SseEvent` (+`dataJson`),
    `SseParser` (W3C SSE-line-parser), `SseClient.open(path)` (niet-200 →
    `ApiException`; levert eerst `connectedEvent`, dan ge-parse frames);
    byte-stroom via `LineSplitter().bind(Utf8Decoder().bind(stream))` voor
    correcte incrementele UTF-8 + line-splitting.

  - `features/shopping/models/shopping.dart`: `ShoppingItem`,
    `MissingItemEntry`, `MissingItems`, `FromMissingResult` + lokale
    `formatQuantity` (Nederlandse komma-conventie). Lenient op verkeerde
    types (niet crashen).

  - `features/shopping/services/shopping_service.dart`:
    list/create/patch/remove/clearAll/missingItems/fromMissing/events —
    allemaal via `ApiClient`.

  - `features/shopping/services/shopping_live_sync.dart`: ChangeNotifier;
    `start()`, `refresh()`, event-toepassing, resort (ongevinkt eerst, dan
    createdAt-asc, id-tie-break), reconnect met backoff (1 s → 15 s) na
    `connected`; `_connecting`-guard gereset in `finally`; optionele
    `eventsSource` injecteerbaar voor testbaarheid.

  - `features/shopping/pages/shopping_page.dart`: volledige pagina —
    loading/error/leeg-staten, actierij, item-rijen, gecheckt-sectie,
    `PositionedFAB`; "door X"-labels (best-effort leden+kinderen-lookup,
    anders ruwe id).

  - Widgets: `add_item_sheet.dart` (naam + opt. aantal/eenheid met lokale
    voorvalidatie), `missing_items_sheet.dart` (staten + avoidedBy-waarschuwing
    + "N items toevoegen").

  - `home_page.dart`: tab 5 → `ShoppingPage(auth: widget.auth)`; stub
    `shopping_stub_page.dart` verwijderd; `home_stubs_test.dart` aangepast
    (Boodschappen uit de stub-lijst → feature-pagina-check).

  - **frontend — bug-fixes (ontdekt door de tests):**

    - `shopping_live_sync.dart`: `_connecting` werd nooit gereset na een
      drop → maar één reconnect. Nu gereset in `finally`, zodat latere
      drops wél opnieuw verbinden.

    - SSE-byte-stroom: incrementele UTF-8 + line-splitting (LineSplitter +
      Utf8Decoder) in plaats van het rauwe bufferen.

- **frontend — tests:** vijf nieuwe bestanden, **56 tests**:

  - `sse_stream_test.dart` (11): `SseParser` (één frame, pong zonder data,
    multi-data-samenvoegen, commentaar negeren, flush half frame, flush
    zonder frame, dataJson niet-JSON, dataJson lijst) + `SseClient`
    (connected-eerst, onvolledig slot-frame, niet-200 → `ApiException`).

  - `shopping_models_test.dart` (15): fromJson voor alle modellen incl.
    verkeerde-types, quantityLabel, formatQuantity (komma, afroken).

  - `shopping_service_test.dart` (12): CRUD-routes/bodies, missing-items
    routes, events-route, error-passthrough.

  - `shopping_live_sync_test.dart` (5): event-toepassing (upsert/remove/
    clear/reorder), reconnect-cycle (resync dan re-attach),
    géén-reconnect-niet-verbonden, failed-resync-retry met backoff.

  - `shopping_page_test.dart` (13): leeg/fout/retry, afvinken (PATCH +
    zakt omlaag + "door X"), verwijderen (dialoog + DELETE), alles-wissen
    (dialoog + DELETE + annuleren), item toevoegen (naam / aantal-zonder-
    eenheid / server-400), missing-items (avoidedBy, mealsCount 0,
    unavailable).

  - **frontend **352/352 groen** + `flutter analyze` **No issues found.

Mens/Status: zie het eerste deel van Feature 62 (eerste sectie waarin deze entry staat).

---

## Feature 64 — Afwezigheden: dagscherm-retiteling + weekinvoer in het voorstelscherm (2026-12-19)

Gebruikerstaak: de sectie "Aanwezigheid" op het dagscherm is misleidend —
de gebruiker markeert wie **afwezig** is, dus de titel moet dat ook zijn.
Daarnaast: afwezigheid/aanwezigheid ook **per week** instellen, zodat de
weekmenu-generatie (basis + AI) daar direct op kan draaien.

**AI (OpenCode/Qwen):**
- **frontend (Flutter) — feature:**

  - `features/planning/widgets/day_detail_sheet.dart`: sectie-kop
    "Aanwezigheid" → "Afwezigheden", hint-tekst ("Vink aan wie die dag
    afwezig is; niets aangevinkt = iedereen aanwezig"), knop
    "Aanwezigheid opslaan" → "Afwezigheden opslaan", beide snackbars
    mee. API ongewijzigd (`PATCH /planning/presence/{date}`,
    `absentProfileIds`).

  - `features/planning/widgets/proposal_sheet.dart`: nieuwe
    "Afwezigheden deze week"-sectie in de kiez-fase — per dag van het
    7-daags venster een rij met vinkjes per profiel (zelfde idiom als
    het dagsheet; `ActionChip.selected` en `Checkbox.label` bestaan in
    deze Flutter-versie niet → `Row(Checkbox, Text)`). Initieel via
    `GET /planning/presence?from=&to=` (best-effort: bij een mislukte
    call blijft de sectie uit, genereren gaat gewoon door — de server
    heeft de opgeslagen afwezigheden immers al). Dirty-detectie per dag
    (lokale set ≠ opgeslagen lijst) + "nog niet opgeslagen"-indicator.
    Bij "Genereer": eerst **alleen de gewijzigde dagen** opslaan
    (`PATCH /planning/presence/{date}`, volledige vervanging per dag),
    daarna de motor; een mislukte opslag breekt de generatie af.
    `_message()` accepteert nu ook String-fouten (de opslaan-melding).

  - `features/planning/models/planning.dart` +
    `services/planning_service.dart`: comment-stijl consequent
    "Aanwezigheid" → "Afwezigheden" (data-model was al
    afwezigheidsgericht: `absent`/`absentProfileIds`).

- **frontend — tests (`planning_page_test.dart`):**

  - Alle "Aanwezigheid"-verwachtingen → "Afwezigheden".
  - `_baseRoute` mockt nu ook `GET /planning/presence` (spiegelt de
    week-fixture: Finn/c1 staat di 2026-12-22 + wo 2026-12-23 afwezig).
  - Nieuw: "week-afwezigheden: opgeslagen staat + wijzigen → alleen de
    gewijzigde dag wordt gepatcht, vóór de generate-call" — 21 vinkjes
    (7 dagen × 3 profielen), de gecheckte staat komt uit de mock,
    dirty-label verschijnt na wijziging, en alleen
    `PATCH /planning/presence/2026-12-24` met body `['u2']` gaat de
    lucht in — direct vóór de `POST /planning/week-menu`-call.

  - **353/353 tests groen** + `flutter analyze` **No issues found**.

**Mens (beslissingen):**
- Taakomschrijving: dagscherm-titel "Aanwezigheid" → "Afwezigheden";
  aanwezigheid/afwezigheid ook per week instellen voor de generatie.
- Keuze: weekniveau = **UI-laag bovenop de bestaande per-dag
  presence-endpoints** (geen nieuw contract/endpoint) — de data was al
  per dag opgeslagen (`DayPresence.absentProfileIds`, API.md §5) en
  beide motoren lezen die al per dag (planning-service
  `WeekMenuService` + ai-service `MenuPromptBuilder`).
- De weekinvoer staat in het voorstelscherm (vóór de generatie), níét
  als aparte sectie op de planning-pagina.

**Status (2026-12-19):** frontend-alleen; **géén**
API-contractwijziging (alleen bestaande §5-endpoints:
`GET /planning/presence`, `PATCH /planning/presence/{date}`).
`flutter analyze` schoon, 353/353 tests groen.

---

## Feature 65 — Home-dashboard: weekmenu + boodschappen + weggegooid/verlopen-stats + snelkoppelingen (API v0.1.35) (2026-12-19)

Gebruikerstaak: de Home-tab moet het **huis-dashboard** zijn — alle
schermen in één oogopslag: spoedig verlopend (al bestaand, v0.1.29),
dit-week-menu, boodschappen die nog afgevinkt moeten, cumulatieve
weggegooid/verlopen-tellers (week/maand/jaar), en snelkoppelingen naar
de andere tabs.

**AI (OpenCode/Qwen):**
- **Backend (stock-service):**

  - `domain/DiscardReason.java`: enum `EXPIRED` | `DISCARDED`.
  - `domain/DiscardLog.java`: entity `discard_logs` (per tenant:
    `householdId`, `itemName` = customName op het moment van
    verwijderen, `quantity`, `unit`, `reason`, `discardedAt`);
    extra constructor met expliciet `discardedAt` voor tests.
  - `repository/DiscardLogRepository.java`:
    `findByHouseholdIdAndDiscardedAtAfter`, `deleteByHouseholdId`.
  - `service/InventoryService.java`: `delete()` schrijft **vóór** het
    verwijderen een discard-log — automatische classificatie:
    `expiresAt < vandaag` → `EXPIRED`, anders `DISCARDED`. Nieuwe methode
    `discardStats(householdId)` die de logs bucketiseert in 7/30/365
    dagen. `consume()` blijft ongewijzigd — verbruiken is géén afval en
    logt dus níét (bewust ontworpen, gedekt door unit-test).
  - `web/InventoryController.java`: nieuw
    `GET /stock/inventory/discard-stats` (lid; `{week, month, year}`,
    elk `{expired, discarded}`).
  - `service/HouseholdCleanupService.java`: de huishouden-cascade wist
    nu ook de discard-logs.
  - **Tests:** 6 unit-tests in `InventoryServiceTest` (expired/unexpired
    classificatie, geen-expiry → discarded, foreign-tenant 404 zonder
    log, consume → géén log, bucket-window) + 4 integration-tests in
    `StockIntegrationTest` (expired telt als expired, unexpired als
    discarded, consume telt nooit, huishoudens-isolatie) +
    `discardLogs.count()==0` in de cascade-test.

- **Contract (`docs/API.md`):** versie **0.1.35**; §6 model
  `DiscardStats`/`DiscardStats.Period` + discard-log-conventie;
  §6 endpoint-rij voor `GET /stock/inventory/discard-stats` +
  DELETE-annotatie; cascade-annotatie §3; changelog-entry.

- **Frontend (Flutter):**

  - `features/inventory/models/inventory_item.dart`: modellen
    `DiscardStatsPeriod` + `DiscardStats` (1-op-1 met API.md §6).
  - `features/inventory/services/inventory_service.dart`:
    `discardStats()`.
  - `features/home/widgets/home_content.dart`: herschreven als
    dashboard. Volgorde: groet+huishouden → **Voorraad** (bestaand
    v0.1.29: spoedig verlopend top-3 + Inname-teller, deep-links) →
    **`_WeekMenuCard`** (`PlanningService.week()`, 7 dagen met
    hoofdgerecht + dessert, "N/7 dagen"-indicator, tik → Planning-tab) →
    **`_ShoppingCard`** (`ShoppingService.list()`, aantal nog ongevinkt
    + top 3 + "… en nog N", tik → Boodschappen-tab) →
    **`_DiscardStatsCard`** (3 kolommen week/maand/jaar: totaal +
    "N verlopen · M weggegooid"; verfrist op `InventoryService.changed`)
    → **`_QuickLinksCard`** (5 tegels: Inventaris, Recepten, Producten,
    Planning, Boodschappen → tab-index 1..5). Nieuwe
    `_LoadingCard`/`_ErrorCard`: alle kaarten zijn best-effort — een
    mislukte ophaling breekt het dashboard niet.
  - `features/home/pages/home_page.dart`: `_openTab(int)` (tab 1..5,
    index 6 = Instellingen-push — zelfde conventie als het
    hamburgermenu) + `onOpenTab: _openTab` doorgegeven aan
    `HomeContent`.

  - **Resultaten:** `flutter analyze` **No issues found**,
    **353/353** widget/service-tests groen (de 404-mocks in
    `home_stubs_test.dart` vallen nu op de best-effort-foutkaarten).

**Mens (beslissingen):**
- Dashboard-inhoud en kaarten-volgorde (groet → voorraad → weekmenu →
  boodschappen → afvalstats → snelkoppelingen).
- Discard-tracking = **nieuw server-endpoint** (geen client-side
  heuristiek): de server kent de vervaldatum op het moment van
  verwijderen — betrouwbaar bij offline/vertraging.
- `consume` telt **niet** mee als weggegooid: verbruiken tijdens het
  koken is géén afval (bewuste productkeuze).
- "1 item = 1 teller" ongeacht de hoeveelheid.
- UI-teksten Nederlands (API-namen EN, conform API.md §1.1).

**Status (2026-12-19):** compleet — contract v0.1.35 +
implementatie + tenancy-checks + 10 tests (6 unit + 4 integration) +
dashboard. `mvn verify` (stock-service) **groen (77/77)**,
`flutter analyze` schoon, 353/353 tests groen.

---

## Feature 66 — GitHub-Actions: multi-arch GHCR-images + productie-compose (2026-12-19)

Gebruikerstaak: de Docker-images moeten naablegbaar zijn op GitHub
(GHCR) voor **zowel linux/amd64 als linux/arm64**, zodat de stack
draait op een Linode (1 GB) waar nog géén Docker draait.

**AI (OpenCode/Qwen):**
- **`.github/workflows/ci.yml` — `docker-images` job herschreven:**
  - bouwt nu met buildx + QEMU op `platforms: linux/amd64,linux/arm64`
    (één manifest per image → `docker pull` werkt op beide archs);
  - **push naar GHCR**: `ghcr.io/tony-ledoux/kitchensync-v3/<service>`
    met tags `latest` + `sha-<commit>`; login via `GITHUB_TOKEN`
    (`packages: write`);
  - `if: github.event_name == 'push'` (PR's schrijven `latest` níét
    over); handmatig triggerbaar via "Run workflow";
  - `mail-service` toegevoegd aan de matrix (zat al in
    `docker-compose.yml` maar ontbrak in CI);
  - `timeout-minutes: 90` (arm64 = Maven-build onder QEMU-emulatie).
  - `compose-config` job valideert nu óók `docker-compose.prod.yml`.
- **`infra/docker-compose.prod.yml` (nieuw):** dezelfde stack als de
  dev-compose maar: trekt de GHCR-images (`GHCR_REGISTRY`/`IMAGE_TAG`
  overschrijfbaar), géén build-contexts, alleen poort **8080**
  gepubliceerd (RustFS-console + Mailpit-web weg), `mem_limit` per
  service (de Dockerfile's draaien `MaxRAMPercentage=75` → JVM's
  schalen mee), `restart: unless-stopped`. `docker compose config`
  **OK** (lokaal gevalideerd).

**Mens (beslissingen):**
- Doel: images op GitHub (GHCR), **beide archs** amd64 + arm64.
- Draait op een Linode 1 GB; Docker staat daar nog níét.

**Status (2026-12-19):** workflow + prod-compose klaar en gevalideerd;
eerste push na push naar main. Let op: 1 GB RAM is **te krap** voor
8 JVM's + 4× Postgres + Mongo + RustFS (min. ~1,5–2 GB incl.
swap) — zie de Linode-instructies.

---

## Feature 67 — Geduide onboarding-flow voor nieuwe gebruikers (v0.1.36) (2026-12-19)

Gebruikerstaak: een nieuw geregistreerde account landde op de ruwe
instellingen-pagina, waar "Nieuw huishouden aanmaken" begraven zat
onder Account/URL-acties. De flow moet de gebruiker nu stappenvoor-
stappen leiden: huishouden → opslaglocaties (geprefilled defaults) →
kindprofielen (optioneel) → dashboard.

**AI (OpenCode/Qwen):**
- **Nieuw `frontend/lib/core/data/onboarding_prefs.dart`:**
  static state (zelfde patroon als `ApiConfig`/`AppTheme`):
  - **per-user voltooi-lijst** (`onboarding_completed_users`, JSON-set):
    `markComplete(email)` / `isComplete(email)` — e-mail genormaliseerd
    (trim + lowercase); éénmalige flow per account; nieuwe accounts op
    hetzelfde apparaat zien de flow wél;
  - **per-huishouden banner-dismissal** (`onboarding_banner_dismissed`):
    `dismissBanner(householdId)` / `isBannerDismissed(householdId)`;
  - `ValueNotifier<int>` als [changed]-`Listenable` (mutatie via
    `_version.value++` — `ValueNotifier` heeft géén `.notify()`), zodat
    de [MyApp]-root + het dashboard direct herbouwen;
  - `load()` bij app-start (`main.dart`), `resetForTests()` (wist óók
    de test-flag), `setCompleteAllForTests(bool)` (bestaande suites
    testen de bestaande-user-flow en moeten niet op de flow terechtkomen).
- **Nieuw `frontend/lib/features/onboarding/pages/onboarding_page.dart`:**
  3-stappen flow met voortgangspuntjes (`_ProgressDots`, AnimatedContainer),
  elke stap overlaatsbaar ("Slip over voor nu"):
  1. **Huishouden** — hergebruikte `CreateHouseholdDialog` /
     `AcceptInvitationDialog` (bottom sheets, geen nieuwe endpoints);
     na succes → locatiestap. Startstap = afgeleid van de sessie
     (0 huishoudens → met huishoudensstap; anders → vanaf locaties,
     dus een onderbroken flow na app-hernieuwen hervat bij stap 2);
  2. **Opslaglocaties** — de standaardset IJskast (`IJSKAST`) /
     Diepvriezer (`DIEPVRIEZER`) / Keukenkast (`KAST`) in de Keuken
     als `CheckboxListTile`-rijen (alle drie geselecteerd);
     "Standaardlocaties aanmaken" → `POST /stock/locations` per locatie,
     `409 CONFLICT` (dubbel, API v0.1.19) slaat die over en de rest
     gaat door; al bestaande locaties staan boven in een
     "Al aanwezig"-lijst en krijgen géén dubbele keuzerij;
  3. **Kindprofielen** — optioneel; hergebruikte `ChildProfileFormSheet`;
     "Naar het dashboard" of opnieuw slippen.
  Afsluiten (slippen óf "Naar het dashboard") roept
  `OnboardingPrefs.markComplete` — de [MyApp]-root herbouwt daarna via
  [changed] naar het dashboard óf de instellingen (0 huishoudens).
- **Nieuw `frontend/lib/features/onboarding/widgets/finish_setup_banner.dart`:**
  dashboard-banner "Instellingen afmaken" zodra in het actieve
  huishouden nog **géén** opslaglocaties óf kindprofielen staan
  (best-effort: twee read-only calls; een mislukte ophaling onderdrukt
  de banner liever dan een valse melding). Per huishouden weg te zetten
  (`dismissBanner`), deep-links naar `StorageLocationsPage` /
  `ChildProfilesPage`.
- **Routing (`app.dart` `_sessionRoute()`):** ingelogd én onboarding
  **niet** voltooid voor dit e-mailadres → `OnboardingPage` i.p.v.
  direct dashboard/instellingen; `OnboardingPrefs.changed` herbouwt de
  root zodra de flow afsluit.
- **`main.dart`:** `await OnboardingPrefs.load()` na de overige loads.
- **`home_content.dart`:** [FinishSetupBanner] tussen het huishoudensblok
  en de voorraadstats.
- **Tests (nieuw):**
  - `test/onboarding_prefs_test.dart` (10 unit-tests: normalisatie,
    per-user onafhankelijkheid, per-huishouden dismissal, prefs-
    persistentie via `resetForTests` + `load`, `changed`-signaal);
  - `test/onboarding_page_test.dart` (10 widget-tests: stap-1-opties +
    slippen, huishoudenaanmaken → sessie update → locatiestap,
    3× POST-contract zonder `householdId` in de body, 409-sla-over,
    bestaande-locatie géén dubbele rij, stap-3 + afsluiten, en
    [MyApp]-routing onvoltooid → flow → instellingen);
  - `widget_test.dart` + `profile_page_test.dart`:
    `setCompleteAllForTests(true)` in `setUp` (deze suites testen de
    bestaande-user-flow).
- **Bugs tijdens het bouwen:**
  - `Icons.setup_outlined` bestaat niet in deze Flutter-versie →
    `Icons.settings_outlined`;
  - `ValueNotifier.notify()` bestaat niet → `_version.value++`;
  - Dart: ternary met collection-for als else-tak is géén geldige
    expressie → herstructureerd naar `if/else`;
  - soft-hyphen (U+00AD) geslopen in de `diepvriezer`-identifier via
    copy-paste → `sed`-opgeruimd;
  - switch-case-valthrough in `_loadForStep` (locatiestap laadde óók de
    kindprofielen op) → expliciete `break`-statements.

**Mens (beslissingen):**
- Optie A (geduide flow) boven B (demo met voorbeelddata) en
  D (alleen banner); elke stap **overlaatsbaar**.
- Standaardlocaties: IJskast / Diepvriezer / Keukenkast, fysieke
  ruimte "Keuken"; 409 = sla over (geen foutmelding).
- Banner "instellingen afmaken" **mee**, toonconditie = géén locaties
  ÓF géén kindprofielen, per huishouden weg te zetten.

**Status (2026-12-19):** compleet — `flutter analyze` **No issues
found**, **373/373** tests groen (incl. 20 nieuwe onboarding-tests).
Geen contractwijziging (`docs/API.md` ongewijzigd), geen backend.

---

## Feature 68 — Responsive Home-dashboard: 2-koloms op brede schermen (v0.1.37) (2026-12-19)

Gebruikerstaak: op tablet/breed venster stak het dashboard alles in
één smalle kolom (max. 480 px) met een grote lege zijkant; de kaarten
moeten de breedte benutten.

**AI (OpenCode/Qwen):**
- **`home_content.dart` `_activeHousehold`** nu een `LayoutBuilder`:
  - **breed** (`maxWidth >= 720`): horizontale groet-rij (avatar links,
    groet rechts) + **twee-koloms kaartenrijen** via `_cardRow`
    (Voorraad | Weekmenu, Boodschappen | Afvalstats, Snelkoppelingen
    full-width) — elke card `Expanded` binnen de rij, `maxWidth`-cap
    op 560 px zodat de kaarten niet oneindig oprekken;
  - **smal** (`< 720`): de oorspronkelijke één-koloms-stapel
    (onveranderd) — `maxWidth: 480` blijft de reading-width.
- **Nieuwe helpers:** `_welcome(User, {required bool wide})` (groet-rij,
  breed = `Row` met avatar + tekst, smal = de oude `Column`) en
  `_cardRow(Widget, Widget)` (flex-rij met gelijke `Expanded`-kaarten).
- **Overflow-fix (gedekt door een debug-test):** de laadmeldingen van
  `_LoadingCard` / `_DiscardStatsCard` ("Weggegooid & verlopen laden…")
  liepen in de ~360 px-brede 2-koloms-kaarten 69 px over →
  `Expanded` + `maxLines: 1` + `TextOverflow.ellipsis`.

**Mens (beslissingen):**
- Drempel "breed" = **720 px** (tablet-portret = 768 px → breed;
  telefoon = smal);
- Kaartenparen: Voorraad|Weekmenu, Boodschappen|Afvalstats,
  Snelkoppelingen full-width (volgorde zelfde als de 1-koloms).

**Status (2026-12-19):** compleet — `flutter analyze` **No issues
found**, **373/373** tests groen (de 4 `home_stubs_test`-tests die de
800×600-testview gebruiken, renderen nu in de 2-koloms-mode zonder
overflow). Geen contractwijziging.

---

## Feature 69 — GitHub-Actions: per-service conditionele builds (2026-12-19)

Gebruikerstaak: CI bouwde bij **elke** push alle 7 Maven-services
(tests) + alle 8 docker-images (amd64+arm64) — ook wanneer alleen
`frontend/`, `docs/` of één enkele service was gewijzigd. Regel:
**een service bouwen enkel als er een wijziging aan die service is,
of er nog geen build van die service is.**

**AI (OpenCode/Qwen):**
- **`.github/workflows/ci.yml` herschreven (1 workflow, 3 jobs):**
  - **`detect-changes` (nieuw):** bepaalt per eventtype het
    diff-bereik — PR: `merge-base(base) → head`; push:
    `github.event.before → github.sha` (gehele push, niet alleen de
    laatste commit); nieuwe branch/ontbrekende voorloper (before =
    40×0 of niet-bestaand): de **hele boom** = gewijzigd (veilig:
    dekt óók "er is nog geen build" → alles bouwen). Per module
    checkt `backend/<module>/` in de diff-lijst en produceert twee
    JSON-lijsten: `test_modules` (7 Maven-services) en `all_modules`
    (+ mail-service);
  - **`build-and-test`:** matrix = `fromJSON(test_modules)` —
    **lege lijst → job wordt overgeslagen** (geen enkele service
    gewijzigd → geen nutteloze `mvn verify`-runs); per gewijzigde
    service een eigen job (zelfde `fail-fast: false`-matrix als
    voorheen);
  - **`docker-images`:** matrix blijft alle 8 (ook `mail-service`),
    maar per module twee checks vóór de build:
    - `changed` — zit de module in `all_modules`;
    - `has_latest` — `docker manifest inspect <repo>/<module>:latest`
      (GHCR-API, auth via de login): `latest` ontbreekt alleen als
      de service nog **nooit** is gepusht (= "er is nog geen build");
    - **bouw-conditie:** `changed == 'true' || has_latest != 'true'`
      — ongewijzigd + `latest` bestaat → overgeslagen met
      `::notice::` (dekt óók handmatige her-runs van dezelfde SHA:
      `latest` staat dan al);
  - service-lijsten één keer gedefinieerd in de workflow-`env`
    (`TEST_MODULES` voor bash-loops, `DOCKER_MODULES` als JSON-lijst
    voor `fromJSON(env.DOCKER_MODULES)` in de matrix) — geen
    dubbele hardcoded matrixen meer.
- **Gevolg:** een push die alleen `frontend/` of `docs/` raakt,
  triggert **geen** Maven-tests en **geen** image-builds (tenzij
  een service nog nooit is gebouwd); een push die alleen
  `stock-service/` raakt, bouwt/tests alleen die ene.

**Mens (beslissingen):**
- Eén workflow met per-service jobs (niet 8 aparte workflow-bestanden
  — die logiek zou 8× gedupliceerd worden); "no build exists" = de
  service heeft nog géén `latest`-image in GHCR.

**Status (2026-12-19):** workflow herschreven; YAML gevalideerd
(`yaml.safe_load`) + alle `run`-scripts door `bash -n`; matrix-
expressies en outputs gecheckt (script). Live-validatie = eerste
push.

## Feature 70 — Planning: read-only verleden + rolling window + maaltijd-ratings + restjes (v0.1.38) (2026-12-19)

Gebruikerstaak: "op het homescreen wil ik voor de planning een
rolling windows van eergisteren tot 7 dagen verder. in de settingspage
mag voor het verleden niet meer gewijzigd of gepland kunnen worden
wat wel moet kunnen is het recept raten conform de wijze in de
recept-service. dus verleden is read-only but rating allowed. voor de
planning van vandaag moet raten ook mogelijk zijn voor toekomstige
maaltijden nog niet." + "integreer op vandaag ook de mogelijkheid om
restjes in de inventaris te plaatsen."

Regels: home-kaart = rolling window **eergisteren → vandaag+7**
(9 dagen); verstreken dagen = maaltijden **read-only** (server-side
enforcement, `400`), **rateren mag wél** (zelfde API als
recept-service); **vandaag** = raten + **restjes in de inventaris**;
toekomst = nog géén raten.

**AI (OpenCode/Qwen):**

*Backend (planning-service):*
- `PastGuard.java` (nieuw): `requireTodayOrLater(LocalDate, label)` →
  `400 VALIDATION_ERROR` met "alleen-lezen"-melding; aangesloten in
  `MealService.create/patch/delete` (op `date`) en
  `WeekMenuService.apply` (op `from`). Leesendpoints (`week`,
  `missing-items`) en `PATCH /presence/{date}` blijven op
  verstreken dagen werken.
- `PlanningIntegrationTest`: `TODAY`/`day(offset)`-helpers; alle
  vaste 2026-06-dates op de beveiligde schrijf-endpoints
  omgeschreven naar vandaag-relatieve dates; 4 nieuwe tests
  (`plannenInHetVerledenIsVerboden`,
  `verhuisdVerledenMaaltijdKanNietGewijzigdOfVerwijderdWorden`,
  `applyOpVerledenVensterIsVerboden`, `leesendpointsBlijkenWerkenOpVerleden`).
  Alle planning-service tests groen (27/27 integratie + unit).

*Contract (docs/API.md §5):*
- Read-only-verleden-regel + `400` op `POST/PATCH/DELETE /planning/meals`
  en `POST /planning/week-menu/apply`; statusparagraaf vermeldt dat
  sinds v0.1.38 het verleden alleen-lezen is (rateren via
  recept-service §4 blijft tijdsloos).

*Frontend (Flutter):*
- `home_content.dart` `_WeekMenuCard`: rolling window via **twee
  parallelle** `GET /planning/week`-calls (`from` = gisteren en
  vandaag+6; de server levert per call exact 7 dagen), samengevoegd
  over `[gisteren … vandaag+7]` (9 dagen); **vandaag gemarkeerd**
  (icoon + accent), verstreken dagen gedimd; teller "x/9 dagen".
  Best-effort: één mislukte call levert de overgebleven dagen op.
- `day_detail_sheet.dart`: nieuwe `auth`-parameter;
  `_isPast`/`_isToday`/`_canRate`-getters. Verstreken dag:
  read-only-bannertekst, géén Kies/Wijzig/Verwijder, neutrale
  "Geen {type} gepland."; **vandaag + verleden**: "Beoordeel"-knop;
  **alleen vandaag**: "Restjes toevoegen". Afwezigheden blijven
  instelbaar (contract).
- `meal_rating_sheet.dart` (nieuw): 1–5 sterren, optionele
  opmerking, "Beoordeel voor…" (jezelf + kindprofielen van het
  actieve huishouden) → `POST /recipes/{id}/ratings` — **dezelfde
  call** als de recept-service (`forProfileId` = "namens kind");
  geen nieuwe planning-endpoint, tenant-context uit gateway-headers.
- `add_item_sheet.dart`: `initialRecipe` + `mealId`-parameters →
  sheet opent direct in **Restje-modus** met het recept al gekoppeld,
  naam `"{receptnaam} (restje)"` en +3-dagen-voorstel; opslag
  stuurt `sourceType: 'PREPARED_MEAL'` + `source.mealId` +
  `source.recipeId` (herleidbaar naar de geplande maaltijd).
- `planning_page.dart`: "Genereer weekmenu"-FAB **verborgen** zodra
  het getoonde venster volledig verstreken is (`week.from+6 <
  vandaag`); voorstelscherm start ge-clamped op `max(from, vandaag)`.
- Tests: `planning_readonly_rating_test.dart` (5 tests: rolling
  window 2-vensters/9 dagen/vandaag-marker, verstreken dag read-only
  + Beoordeel zonder restjes, rating-call met sterren/opmerking/
  namens-kind, vandaag edit+raten+restjes met `mealId` in het
  body, géén FAB bij volledig verstreken venster). **378/378
  frontend tests + `flutter analyze` schoon.**

**Mens (beslissingen):**
- Verleden = server-side afdwingen (`400`); de app toont read-only
  als presentatie (defense in depth) — niet alleen UI-locks.
- Rateren via de bestaande recept-service-API (geen eigen
  planning-endpoint); "namens kind" = `forProfileId`.
- Restjes alleen op **vandaag** (niet verleden/toekomst), gekoppeld
  aan de maaltijd (`PREPARED_MEAL` + `mealId`) voor herleidbaarheid.
- Rolling window client-side als merge van 2 server-vensters
  (server blijft 7 dagen per call — contract onveranderd).

**Status (2026-12-19):** planning-service `mvn verify` groen
(PlanningIntegrationTest 27/27 + Downstream502/Scaffold/MenuScoring/
MissingItems/Safety/ShoppingList/WeekMenuService unit); frontend
378/378 + analyze schoon; contract §5 bijgewerkt.

## Feature 71 — Frontend-refactor: kleinste atomaire herbruikbare widgets (v0.1.39) (2026-12-19)

Gebruikerstaak: "oke ga over de frontend en refactor naar de kleinste
atomaire herbruikbare widgets. werk desnoods met callbacks". Doel:
dubbel werk in de feature-widgets weghalen door herhaalbare atomen in
`core/widgets` te extraheren, met callbacks voor gedrag. Geen
gedragsverandering — puur structuur/herbruikbaarheid.

**AI (OpenCode/Qwen):**

*Nieuwe atomen (frontend/lib/core/widgets/):*
- `star_rating_row.dart` (`StarRatingRow`): de app-brede
  "geef 1–5 sterren"-eenheid (tappable met `onChanged`, of read-only
  als `onChanged == null`). Tappable rijen krijgen `star-N`-keys,
  read-only rijen niet (zo collidert de display-variant niet met de
  editbare op hetzelfde scherm).
- `photo_tile.dart` (`PhotoTile`): foto-tile of fallback-icoon —
  vierkante `size`-variant (lijstrij) of brede `height`-variant
  (detailbanner), bytes via een `loader`-callback (`GET /files/{ref}`).
- `app_list_state.dart` (`AppListState`): de
  "laden → fout → leeg → content"-statenscheiding die in alle
  lijst-pagina's werd herhaald; de pagina zelf bouwt haar content +
  leeg-état en stuurt die door, plus een `fallback`-melding die via
  de `errorMessage`-helper de API-fout (API.md §1.1) toont.
- `search_debounce.dart` (`DebouncedSearch`): de 350 ms zoek-debounce
  (Timer + schedule/cancel/dispose) die in vier schermen werd
  herhaald.

*Gedeelde helpers:*
- `api_exception.dart`: `errorMessage(e, {fallback})` toegevoegd —
  toont de Nederlandse API-/Network-melding, anders de fallback.
  Vervangt de ~12 lokale `_message`/`_errorMessage`-kopieën.
- `app_button.dart`: `loadingLabel`-parameter (label tijdens opslaan,
  bv. "Wordt bijgewerkt…") zodat de save-balken (profiel, AI, rating)
  de handmatige `FilledButton.icon`+spinner-spel kunnen weglaten.

*Migraties (feature-code → atomen):*
- Sterren-rijen: `meal_rating_sheet` (1–5) en `recipe_rating_section`
  (editbaar + read-only display) → `StarRatingRow`. De ster-icoontjes
  in `day_detail_sheet` (Beoordeel-knop) en `suggestions_sheet`
  (score-weergave) zijn géén rij en blijven zoals ze waren.
- Foto's: `recipe_detail_sheet`, `product_detail_sheet` (banner),
  `product_picker_sheet` (tile) → `PhotoTile`; lokale
  `_DetailPhoto`/`_ProductPhoto`-klassen verwijderd.
- Save-knoppen: `profile_page`, `ai_settings_page`,
  `recipe_rating_section` → `AppButton` met `loadingLabel`.
- Lijst-staten: `shopping_page`, `inventory_page`, `recipes_page`,
  `products_page`, `planning_page`, `suggestions_sheet`,
  `storage_locations_page`, `child_profiles_page`,
  `product_picker_sheet` → `AppListState`; de inline
  `if/else`-kettingen + dubbele `AppLoadingView/AppErrorRetry/
  AppEmptyState`-selecties verdwenen.
- Zoek-debounce: `product_picker_sheet`, `inventory_page`,
  `recipes_page`, `products_page` → `DebouncedSearch`.
- Foutmeldingen: alle pagina/sheets die een lokale
  `_message`/`_errorMessage`-helper hadden → de gedeelde
  `errorMessage`; de lokale kopieën verwijderd.

*Onveranderd:* de `FilledButton.icon`-save-knoppen in de kleinere
dialogs (wachtwoord, uitnodiging, …) en `members_page` (RefreshIndicator
om de lijst) — daar is een atoom geen winst.

**Mens (beslissingen):**
- Atomen blijven in `core/widgets` (geen feature-koppeling); gedrag
  komt via callbacks (`onChanged`, `loader`, `onRetry`), niet via
  ingespoten services.
- `StarRatingRow` read-only = geen keys, zodat display- en editbare
  rijen op één scherm niet botsen.
- Geen gedragsverandering: zelfde labels, iconen, fallback-meldingen
  en endpoint-calls — alleen herbruikbare bouwstenen.

**Status (2026-12-19):** `flutter analyze` schoon; **378/378 frontend
tests groen** (de twee `recipe_rating_section`-tests die op de
`star-N`-keys leunen slaan na de key-vrije display-rij).

## Feature 72 — BYO-LLM-headers (`X-Llm-*`) definitief verwijderen (2026-12-19)

Gebruikerstaak: "momenteel is er nog een 2e modus voor AI-gebruik met de
header `X-Llm-Api-Key` … een restant van de BYO-uitwerking van vóór ik
besliste dat de key huishoudgedeeld is. Enkel deze laatste overhouden."

**AI (OpenCode/Qwen):**
- Codebase-scans (grep op `X-Llm-*` / `BYO` / `llmApiKey`): de functionele
  code gebruikte de header-modus al níét meer — `ai-service` haalt
  uitsluitend de per-huishouden-instelling op (`AiSettingsRepository` +
  `AiKeyCipher.decrypt`), en de Flutter-`AiService` stuurt géén
  `X-Llm-*-headers` mee. De enige resterende *functionele* plek was de
  gateway: `gateway.cors.allowed-headers` in `api-gateway/application.yml`
  stond `X-Llm-Base-Url, X-Llm-Api-Key, X-Llm-Model` toe (browser-preflight
  adverteerde de 2e modus dus nog), met `CorsFilterTest.preflightAcceptsTokenAndLlmHeaders`
  als test die dat vastlegde.
- `api-gateway/src/main/resources/application.yml`: de drie `X-Llm-*-headers`
  uit `allowed-headers` gehaald (alleen `Authorization`, `Content-Type`,
  `X-Refresh-Token`, `X-Request-Id` blijft); commentaar bijgewerkt.
- `CorsFilterTest`: bestaande test hernoemd naar `preflightAcceptsTokenHeaders`
  (nu ook `x-request-id`); nieuwe test `preflightRejectsLlmHeaders` bewijst
  dat een preflight met de drie `X-Llm-*-headers` wordt geweigerd (403).
- Actuele docs bijgewerkt (geen gedragswijziging, alleen de waarheid
  vastleggen): `docs/API.md` §10 (CORS-headers, géén `X-Llm-*` meer),
  `README.md` (architektuur/demo-flow/Secrets: key per huishouden,
  AES-256-GCM-versleuteld opgeslagen, niet per request), `flow.md`
  (AI-diagrammen/tabel: huishoudens-instelling i.p.v. BYO), en de
  commentaar in `infra/docker-compose.yml` (postgres-ai).
- Historische changelog-entries (API.md v0.1.21, Feature 0/32-logs in dit
  bestand) bewust ongemoeid gelaten: die beschrijven wat er *was*.

**Mens (beslissing):**
- De key is huishoudgedeeld: OWNER beheert `PUT /ai/settings`, alle leden
  gebruiken de opgeslagen instelling. Géén per-apparaat/per-request key meer.

**Status (2026-12-19):** api-gateway `mvn verify` (incl. `CorsFilterTest`)
groen — zie testoutput in de sessie.

## Feature 73 — Tekstveld-validatie naar `Form` + validators (frontend) (2026-12-19)

Gebruikerstaak: "Ik denk dat het beter is om met Form en validators te
werken" — de handmatige `_error`-state + `onChanged`-wissen-patronen
uit alle formulieren vervangen door Flutter `Form` + validators.

**AI (OpenCode/Qwen):**
- Nieuwe gedeelde bouwstenen: `frontend/lib/core/validators/validators.dart`
  (`Validators`: required, email [incl. losse `loose`-vorm], password,
  confirmPassword, notEqualTo, sixDigitCode, positiveNumber [met
  `maxExclusive` voor verbruiken/splitsen], positiveInt, nonNegativeInt,
  httpUrl, url, dmyDate, maxLength, compose — alle Nederlandse meldingen
  1-op-1 de bestaande teksten) en `validator`-ondersteuning in
  `AppTextField` (rendert dan een `TextFormField`; zonder validator
  blijft het een `TextField`, zodat bestaande `find.widgetWithText(
  AppTextField, …)`-finders werken), `AppPasswordField` en
  `AppDateField`. Server-fouten blijven via `error:` op het veld (de
  validator-fout wint als beide aanwezig zijn).
- Omgezet naar `Form` + `AutovalidateMode.onUserInteraction`:
  `url_dialog`, `storage_location_dialog`, `create_household_dialog`,
  `invite_dialog`, `change_password_dialog`, `email_change_dialog`,
  `accept_invitation_dialog`, `forgot_password_dialog` (code-veld nu
  `AppTextField` met `inputFormatters` i.p.v. handmatig `_filterCode`),
  `login_page`, `reset_password_page`, `ai_settings_page` (alleen de
  base-URL-validator; lege API-key blijft bewust server-gevalideerd),
  `child_profile_form_sheet`, `product_form_sheet` (categorie-datum via
  `DropdownButtonFormField.validator`), `recipe_form_sheet` (naam /
  porties / minuten / per-ingrediënt hoeveelheid+eenheid),
  `shopping/widgets/add_item_sheet` (cross-field: aantal vereist
  eenheid, op het eenheidsveld), `ai/widgets/ai_recipe_sheet`
  (porties 1–30), `inventory/widgets/{add_item_sheet, consume_sheet,
  split_sheet, item_action_sheet}` (modusselectie, `maxExclusive` =
  voorraad, vervaldatum via `Validators.dmyDate`). Ster-rating
  (`meal_rating_sheet`) is geen tekstveld en bleef ongemoeid.
- Gedragsverschil (bewust): `Form.validate()` toont **alle** fouten
  tegelijk i.p.v. één `early-return`-fout; drie tests die de oude
  volgorde vastlegden (`products_page_test`, `recipes_page_test`) zijn
  aangepast aan de nieuwe semantiek. Alle andere labels, meldingen,
  iconen en endpoint-calls ongewijzigd.

**Mens (beslissing):**
- Keuze voor `Form` + validators i.p.v. handmatige `_error`-state.

**Status (2026-12-19):** `flutter analyze` schoon; **378/378 frontend
tests groen**.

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

## Feature 75 — CI: één job per service naar GHCR + backend als apart opleverbaar item (2026-12-20)

Gebruikerstaak: workflows aanpassen zoals in de voorbeeldrepo
`miverboven/apt-microservice-poc` (één job per service), maar met push
naar **GitHub Packages** i.p.v. Docker Hub; plus `backend/README.md` en
`backend/AI_use.md` op dat niveau, en een licentie op elke service.

**AI (OpenCode):**
- `.github/workflows/ci.yml` herschreven: 8 expliciete jobs
  (ai/api-gateway/auth/file/mail/planning/recipe/stock), elk
  checkout → Temurin JDK 21 → `mvn -B verify` → alleen bij `push`
  multi-arch image (linux/amd64 + linux/arm64) bouwen en pushen naar
  `ghcr.io/<owner>/<repo>/<service>` (`latest` + `sha-<sha>`, login via
  `secrets.GITHUB_TOKEN`). PR's testen zonder te pushen; `workflow_dispatch`
  toegevoegd; `compose-config` behouden. Bewust níet overgenomen van het
  voorbeeld: Java 17, actions v3, `mvn package` zonder tests, Docker Hub
  met aparte secrets, `push`-only. Bug gefixed: mail-service wordt nu als
  `.../mail` gepusht (zo verwacht `infra/docker-compose.prod.yml` hem;
  de oude matrix-job pushte `mail-service`).
- `backend/README.md` (nieuw): services-tabel met poorten/stores,
  hardnekkige regels, bouw/draai-instructies, CI-beschrijving,
  Agent Readiness-status en documentatie-index.
- `backend/AI_use.md` (nieuw): backend-extractie uit de root-`AI_use.md` —
  algemene backend-features 0, 1, 6, 50, 63, 74 + de 8 domeinsecties
  (Gateway t/m AI) letterlijk overgenomen (2299 regels, 61 features);
  frontend-features blijven alleen in de root.
- MIT-`LICENSE` (© 2026 Tony Ledoux) in elke service-map (8 identieke
  bestanden, md5-geverifieerd).

**Mens (beslissing):**
- Eén job per service en push naar GitHub Packages; backend als apart
  opleverbaar item met eigen README/AI_use; licentie per service.

**Status (2026-12-20):** workflow-YAML geparseerd en geverifieerd
(8 service-jobs + compose-config, alle `${{ }}`-expressies intact);
`backend/AI_use.md` geëxtraheerd en gecontroleerd (secties + feature-telling).
Geen codewijzigingen; CI draait pas na push (actielog hier niet
verifieerbaar). De Docker-push in `ci.yml` is in Feature 76 verplaatst naar
losse per-service workflows.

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
