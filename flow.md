# KitchenSync-V3 — Backend flow (request → response)

Van Flutter-client tot datastore en terug. Alle nummers verwijzen naar
`docs/API.md` (het API-contract is de bron van waarheid).

> Bronnen: `AGENTS.md` (hardnekkige regels), `backend/api-gateway` (routing +
> filters), `backend/ai-service` (AI-flow), `infra/docker-compose.yml`
> (netwerken: `kitchensync-edge` / `kitchensync-internal`).

---

## 1. Grote lijn

```
                        ┌─────────────────────────────────────────────────────┐
                        │  Flutter-app (mobile / web)                        │
                        │  ApiConfig → http://<host>:8080                   │
                        └───────────────────────┬─────────────────────────────┘
                                                │ HTTPS, Authorization: Bearer <access>
                                                ▼
                        ┌─────────────────────────────────────────────────────┐
                        │  api-gateway  (:8080, WebFlux)        [edge-net]   │
                        │                                                    │
                        │   CORS → Rate-limit → Auth (JWT + refresh) → route │
                        └───┬──────┬──────┬──────┬──────┬────────────────────┘
          /auth/**          │      │      │      │      │
          /recipes/**  /planning  /stock /files /ai/**
                          ▼      ▼      ▼      ▼      ▼
   ┌──────────────┐ ┌──────────────┐ ┌───────────┐ ┌───────────┐ ┌──────────────┐
   │ auth-service │ │recipe-service│ │ planning  │ │  stock    │ │ file-service│
   │    :8081     │ │    :8082     │ │ service   │ │ service   │ │    :8085    │
   │  (Postgres)  │ │  (Mongo)     │ │  :8083    │ │  :8084    │ │  (RustFS/S3)│
   └──────┬───────┘ └──────┬───────┘ │ (Postgres)│ │ (Postgres)│ └──────┬───────┘
          │                │         └─────┬─────┘ └─────┬─────┘        │
          │                │               │             │              │
          ▼                ▼               ▼             ▼              ▼
   ┌──────────────┐ ┌──────────────┐ ┌───────────┐ ┌───────────┐ ┌──────────────┐
   │  Postgres    │ │   Mongo      │ │  Postgres │ │  Postgres │ │   RustFS    │
   │  (users,     │ │ (recipes,    │ │ (planning)│ │ (stock)   │ │ (object-    │
   │  households, │ │  products)   │ │           │ │           │ │  storage)   │
   │  tokens…)    │ │              │ │           │ │           │ │             │
   └──────────────┘ └──────────────┘ └───────────┘ └───────────┘ └──────────────┘

   ┌──────────────┐
   │  ai-service  │  :8086  (Postgres: AI-settings) — belt auth- + recipe-service
   └──────────────┘  voor context, belt de LLM rechtstreeks met de opgeslagen
                    huishoudens-key.
   ┌──────────────┐
   │ mail-service │  :8087  — e-mailuitgang voor auth-service (reset/email-change codes)
   └──────────────┘
```

| Port | Service      | Datastore          | Toegang |
|------|--------------|--------------------|---------|
| 8080 | api-gateway  | —                  | **publiek** (edge) |
| 8081 | auth-service | Postgres           | intern |
| 8082 | recipe-service | Mongo            | intern |
| 8083 | planning-service | Postgres      | intern |
| 8084 | stock-service  | Postgres          | intern |
| 8085 | file-service   | RustFS (S3)       | intern |
| 8086 | ai-service     | Postgres (+ externe LLM) | intern |
| 8087 | mail-service   | — (SMTP)          | intern |

De client spreekt **uitsluitend** de gateway aan. Services praten onderling
alleen via HTTP op het interne netwerk (bv. ai-service → auth-service/
recipe-service; auth-service → mail-service).

---

## 2. Elke request: de filter-achtervolging

De gateway draait drie `WebFilter`s in vaste volgorde (`@Order`):

```
  1  CorsConfig          (@Order HIGHEST_PRECEDENCE)
  2  RateLimitWebFilter  (@Order HIGHEST_PRECEDENCE + 1)
  3  AuthWebFilter       (@Order HIGHEST_PRECEDENCE + 10)
  4  route-matching → downstream service
```

```mermaid
sequenceDiagram
    autonumber
    participant C as Flutter
    participant GW as api-gateway
    participant RL as RateLimitWebFilter
    participant AU as AuthWebFilter
    participant S as Service

    C->>GW: POST /recipes  +  Authorization: Bearer <access>
    GW->>GW: CORS-check (origine, methoden, headers)

    GW->>RL: filter 2
    alt token-leesbaar (ook verlopen)
        RL->>RL: key = "user:<sub>"
    else géén/ongeldige token
        RL->>RL: key = "ip:<remoteAddr>"
    end
    RL->>RL: fixed window (std 120 req/min)
    alt limiet overschreden
        RL-->>C: 429 RATE_LIMITED + Retry-After + X-RateLimit-Remaining
    end

    GW->>AU: filter 3
    alt publieke route (register/login/reset/e-mail-change/actuator)
        AU-->>GW: doorgestuurd, géén token vereist
    else POST /auth/refresh
        AU-->>C: 404 RESOURCE_NOT_FOUND (nooit publiek routeerbaar)
    else Bearer ontbreekt
        AU-->>C: 401 UNAUTHENTICATED
    end

    AU->>AU: RS256-verify (signatuur + exp + issuer)
    alt access token geldig
        AU->>AU: Authorization + X-Refresh-Token STRIPpen
        AU->>S: doorgestuurde request + X-User-Id, X-Household-Id, X-Household-Role
    else access verlopen (signatuur wél geldig)
        AU->>AU: X-Refresh-Token header vereist, anders 401 SESSION_EXPIRED
        AU->>S: (auth-service) POST /auth/refresh (INTERN, niet via route)
        alt refresh ok (rotatie: nieuwe access + refresh)
            AU-->>C: response + X-Access-Token, X-Refresh-Token headers
            AU->>S: originele request doorsturen (met nieuwe claims)
        else reuse/verlopen
            AU-->>C: 401 SESSION_EXPIRED / SESSION_COMPROMISED
        end
    end
```

**Gevolg voor de services:** ze zien *nooit* `Authorization` of
`X-Refresh-Token` (AGENTS.md: token-strippen). De tenant-context komt
**uitsluitend** uit de drie gateway-headers:

| Header              | Betekenis |
|---------------------|-----------|
| `X-User-Id`         | de aangemelde gebruiker (altijd aanwezig, ook in setup-sessie) |
| `X-Household-Id`    | actief huishouden (afwezig = setup-sessie, API.md §2.1) |
| `X-Household-Role`  | `OWNER` / `MEMBER` (afwezig in setup-sessie) |

Elke service-check is daarom simpel: **buiten-jouw-`householdId` = 404**
(niet 403 — anti-lek), niet "mag ik?" maar "is dit van jou?".

---

## 3. Een gewone API-call (voorbeeld: `GET /recipes?page=0&size=20`)

```mermaid
sequenceDiagram
    autonumber
    participant C as Flutter
    participant GW as api-gateway
    participant RC as recipe-service
    participant M as Mongo

    C->>GW: GET /recipes + Bearer access
    GW->>GW: filterketen (CORS -> rate-limit -> auth -> route)
    GW->>RC: GET /recipes (+ X-User-Id, X-Household-Id, X-Household-Role)
    RC->>RC: RecipesController: headers lezen (geen body-tenancy!)
    RC->>RC: RecipeService.list(householdId, page, size)
    RC->>M: query {householdId: id} + page/sort
    M-->>RC: documenten
    RC->>RC: DTO-mappen (Recipe -> RecipeDto)
    RC-->>GW: 200 {content, page, size}
    GW-->>C: 200 (doorgegeven, eventueel + X-RateLimit-Remaining)
```

### 3.1 Fouten

Elke service heeft een `@RestControllerAdvice`
(`web/ApiExceptionHandler`) die **alle** uitzonderingen naar het contract-
foutformaat (API.md §1.1) vertaalt:

```json
{
  "code": "VALIDATION_ERROR",
  "message": "De invoer is onvolledig of ongeldig.",
  "details": { "name": ["is verplicht."] }
}
```

```mermaid
flowchart LR
    A[Controller] --> B{validatie ok?}
    B -- ja --> C[Service] --> D[Repository]
    B -- nee --> E[ApiException 400 VALIDATION_ERROR]
    C --> F{tenant-check: householdId matcht?}
    F -- ja --> D
    F -- nee --> G[ApiException 404 RESOURCE_NOT_FOUND]
    D --> H[200 + DTO]
    E --> I[RestControllerAdvice]
    G --> I
    I --> J["Gelijkluidend JSON-error (status, code, message, details)"]
```

Gedeeld gedrag: `ApiException(status, code, message, [details])` → handler →
exact het contractformaat. Geen ad-hoc JSON (AGENTS.md).

---

## 4. De AI-flow (diepte: `POST /ai/generate-recipe`)

De grootste flow in de stack: één request fanaat naar drie services, één
externe LLM-call, en strikte parse/validatie terug.

```mermaid
sequenceDiagram
    autonumber
    participant C as Flutter
    participant GW as api-gateway
    participant AI as ai-service
    participant PG as Postgres (settings)
    participant AU as auth-service
    participant RS as recipe-service
    participant LLM as LLM-provider (huishoudens-instelling)

    C->>GW: POST /ai/generate-recipe {description?, category?, portions?}
    GW->>AI: (na filterketen) + X-User-Id, X-Household-Id, X-Household-Role

    Note over AI: RecipeGenerationService.generate()
    AI->>PG: AiSettingsRepository.findById(householdId)
    alt geen instelling
        AI-->>C: 400 LLM_CONFIG_MISSING (eigenaar moet eerst instellen)
    end
    AI->>AI: AiKeyCipher.decrypt(apiKeyEnc)  (opgeslagen huishoudens-key, AES-256-GCM)
    alt key niet leesbaar
        AI-->>C: 400 LLM_CONFIG_MISSING
    end

    Note over AI: ContextClient.fetch() — alle calls hierna zijn parallel (Fan-out)
    AI->>RS: GET /recipes/products?scope=global|household (gepagineerd)
    RS-->>AI: productcatalogus (id, naam, eenheid, allergenen)
    AI->>RS: GET /recipes?page=0 (bestaande recepten, anti-overlap)
    RS-->>AI: recept-namen
    AI->>RS: GET /recipes/product-categories
    RS-->>AI: {id: naam}
    AI->>RS: GET /recipes/allergens
    RS-->>AI: {slug: label}
    AI->>AU: GET /auth/households/{id}/members
    AU-->>AI: leden + kinderen met allergenen & avoidProducts

    AI->>AI: PromptBuilder.buildSystemPrompt() + buildUserPrompt(req, ctx)
    AI->>LLM: chat(baseUrl, Bearer apiKey, model, system, user)
    LLM-->>AI: ruwe tekst (ideaal: één JSON-object)

    AI->>AI: ProposalParser.parseProposal(raw, ctx)
    alt antwoord onherkenbaar / leeg
        AI-->>C: 502 LLM_RESPONSE_INVALID
    end
    AI->>AI: validatie: naam/stappen/Ingrediënten aanwezig, productId uit catalogus (onbekend gaat naar newProducts), allergeen-safety
    alt allergeen-clash
        AI-->>C: 502 LLM_RESPONSE_INVALID ("bevat het allergeen …")
    end
    AI-->>GW: 200 RecipeProposal (voorstel — niets bewaard!)
    GW-->>C: 200 + RecipeProposal
```

Kernregels (API.md §8):

- **Alleen een voorstel** — de service schrijft niets weg; de gebruiker
  keurt goed (→ dan pas `POST /recipes` in recipe-service).
- **Allergeen-safety is niet onderhandelbaar**: een te-voorkomend allergeen
  in een bestaand product → 502, nooit "afgemaakt" door de AI.
- **De LLM-key reist alleen** in de `Authorization`-header van de LLM-call
  — nooit in de payload, nooit naar een andere service.
- **Best-effort vs. hard-falen**: recept-namen (anti-overlap) mogen falen;
  productcatalogus, categorieën, allergenen-list en dieet-profiel falen hard
  (`502 CONTEXT_UNAVAILABLE`), want zonder die data is het voorstel niet
  te valideren.

De ai-service belt de zusterservices **intern** (geen gateway): het stuurt
zelf de `X-User-Id`/`X-Household-Id`-headers door (`ContextClient.getJson`)
— dezelfde contract-headers die de gateway normaal zet.

---

## 5. E-mail-flows (auth-service → mail-service)

```mermaid
sequenceDiagram
    participant C as Flutter
    participant AU as auth-service
    participant ML as mail-service
    participant SMTP as provider

    Note over C,AU: wachtwoord-reset (API.md §2.4 / v0.1.8)
    C->>AU: POST /auth/password-reset/request {email}
    AU->>ML: POST /mail/send (afgeronde inhoud)
    ML->>SMTP: e-mail
    SMTP-->>ML: ok
    ML-->>AU: 202 (altijd — e-mail-existence niet lekken)
    AU-->>C: 202 (zelfde)

    Note over C,AU: e-mailadres wijzigen (v0.1.13) zelfde patroon: code + e-mailadres zijn de check
    Note over C,AU: de server munt de token (client stuurt nooit een token)
```

`mail-service` is een dunne uitgangslayer: auth-service bepaalt *wat* er
verstuurd wordt, mail-service bepaalt *hoe* (SMTP, foutcodes `SMTP_ERROR`).

---

## 6. Sessie- en tenancy-overzicht

```
  Setup-sessie (nog geen huishouden)        Huishoudens-sessie
  ─────────────────────────────────────     ───────────────────────────────────
  claims: {sub, iat, exp, iss}              claims: {sub, householdId,
  headers: X-User-Id (alleen)               householdRole, iat, exp, iss}
  headers: X-User-Id, X-Household-Id,
           X-Household-Role
  endpoints: register/login/huishoudens-    endpoints: alles in het huishouden
           aanmaken/uitnodiging-accepten    (buiten-jouw-tenant = 404)
```

**Refresh-rotatie** (API.md §2.2): elke refresh geeft een *nieuw*
refresh-token; hergebruik van een al-roterede invalideert **alle**
sessies van die gebruiker+huishouden (reuse-detectie → 401
`SESSION_COMPROMISED`, alle andere sessies weg).

---

## 7. Endpoint → service (snelle lookup)

| Prefix | Service | Voorbeeld |
|--------|---------|-----------|
| `/auth/register`, `/auth/login` | auth | publiek |
| `/auth/me/**` | auth | profiel, wachtwoord, huishoudens |
| `/auth/households/**` | auth | maken, lidmaatschap, uitnodigingen |
| `/auth/password-reset/**` | auth → mail | reset-flow |
| `/auth/email-change/**` | auth → mail | e-mailwijziging |
| `/recipes/**`, `/recipes/products/**` | recipe (Mongo) | recepten + catalogus |
| `/recipes/product-categories`, `/recipes/allergens` | recipe | masterlists |
| `/planning/**` | planning | weekplanning, boodschappenlijst (SSE-events) |
| `/stock/**` | stock | voorraad, locaties |
| `/files` | file (RustFS) | upload/stroom/verwijder (JPEG/PNG) |
| `/ai/settings`, `/ai/models` | ai | LLM-instelling per huishouden (OWNER beheert) |
| `/ai/generate-recipe` | ai → auth+recipe+LLM | receptvoorstel (alleen voorstel) |

Alles andere = **404** (de gateway routeert alleen de zes prefixes).
