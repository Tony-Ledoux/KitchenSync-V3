# KitchenSync API-contract

Versie: **0.1.35** · Datum: 2026-12-19
Dit document is het **enkele bron van waarheid** voor de API. Frontend (Flutter) en backend
bouwen beide hierop; wijzigingen alleen via dit bestand + changelog onderaan.

## 1. Algemene conventies

| Onderdeel | Convenantie |
|---|---|
| Base URL | `https://<gateway>` (alle requests lopen via de gateway; er zijn géén publieke service-URL's) |
| Content type | `application/json; charset=utf-8` (behalve multipart-upload en SSE) |
| IDs | UUIDv4 (`String` in JSON) |
| Datums | ISO-8601 UTC (`2026-12-11T18:30:00Z`), data-only als `LocalDate` (`2026-12-15`) |
| Paginatie | Query-params `page` (0-based, default 0) en `size` (default 20, max 100); response bevat `content`, `totalElements`, `totalPages`, `page`, `size` |
| Tijden | JWT-TTL's als ISO-8601 duration (`PT15M`, `P7D`) in de config |
| Taal | API-namen in het Engels; foutmeldingen in het Nederlands (app-toonbaar) |

### 1.1 Foutformaat (één formaat voor alle services + gateway)

```json
{
  "code": "RESOURCE_NOT_FOUND",
  "message": "Er is geen recept met deze id.",
  "details": { "field": "error-specifieke context (optioneel)" }
}
```

| HTTP | `code` (typisch) | Betekenis |
|---|---|---|
| 400 | `VALIDATION_ERROR` | Request-lijm/fout; `details` = veld→foutenlijst |
| 401 | `UNAUTHENTICATED` / `SESSION_EXPIRED` / `SESSION_COMPROMISED` | Token afwezig/ongeldig, sessie verlopen, respectievelijk refresh-reuse gedetecteerd |
| 403 | `FORBIDDEN` | Geauthenticeerd maar geen recht (bijv. niet-lid van het huishouden) |
| 404 | `RESOURCE_NOT_FOUND` | Niet gevonden **of** buiten jouw tenant (anti-lek: buiten je huishouden = 404, niet 403) |
| 409 | `CONFLICT` | Dubbele e-mail, uitnodiging al gebruikt, al lid, owner-transfer conflict |
| 409 | `REFREEZE_CONFIRMATION_REQUIRED` | Ontdooide (thawed) voorraad naar een DIEPVRIEZER-locatie (v0.1.29); oplossen met `confirmRefreeze: true` |
| 413 | `PAYLOAD_TOO_LARGE` | Upload > 8 MB |
| 429 | `RATE_LIMITED` | Rate limit bereikt; response-header `Retry-After` (seconden) |
| 500 | `INTERNAL` | Onverwachte fout; géén stacktrace naar de client |
| 502 | `CONTEXT_UNAVAILABLE` | Inter-service-context onbereikbaar/onleesbaar (ai-service: huishouden-context; v0.1.31 ook recipe-service: kindprofiel-lookup) — tijdelijk, opnieuw proberen |

## 2. Authenticatie & tenancy

### 2.1 Token-model

- **Access token**: JWT **RS256**, TTL **15 min** (config), claims:

  | Claim | Waarde |
  |---|---|
  | `sub` | `userId` (UUID) |
  | `householdId` | **actief** huishouden (UUID) — 1 per token; **afwezig bij een setup-sessie** |
  | `householdRole` | `OWNER` \| `MEMBER`; **afwezig bij een setup-sessie** |
  | `iss` | `kitchensync` |
  | `iat` / `exp` | tijdstempels |

- **Setup-sessie**: een access/refresh-tokenpar kan ook **zonder** `householdId`/`householdRole`
  worden uitgegeven (alleen `sub`). Die "setup-sessie" ontstaat bij `POST /auth/login` als de user
  **geen** huishouden heeft (dan moet er een aangemaakt of een uitnodiging geaccepteerd worden)
  of **meerdere** huishoudens heeft (dan kiest de app er een via `POST /auth/switch`).
  Met **exact 1** huishouden krijgt de user direct een huishoudensgebonden sessie.
  Een setup-token geldt alleen voor account- en setup-endpoints (`/auth/me`, `/auth/households`,
  `POST /auth/households`, `/auth/switch`, `/auth/logout`, `POST /auth/invitations/accept`);
  per-huishouden resources (recipes, planning, stock, …) zijn er niet mee te bereiken —
  de gateway voert in die context géén `X-Household-Id` mee en de services vereisen die.
   Sinds v0.1.17 is `POST /auth/invitations/accept` **geauthenticeerd** (de aanroeper komt
   uit `X-User-Id`; de setup-sessie volstaat) — zie §3 "Uitnodigingsacceptatie".

- **Refresh token**: opaque random string (256 bit), TTL **7 dagen**, **roterend** (elke refresh
  levert een nieuwe op; de oude wordt onmiddellijk verdaagd). Alleen de **SHA-256-hash** wordt opgeslagen.
  **Reuse-detectie**: een al-roterede refresh die opnieuw wordt gepresenteerd ⇒ alle actieve
  sessies van die user+huishouden worden geïnvalideerd en de gateway antwoordt `401 SESSION_COMPROMISED`.

### 2.2 Flow (gateway-managed refresh)

De app stuurt op **elke** request:
```
Authorization: Bearer <accessToken>
X-Refresh-Token: <refreshToken>
```

Gateway-gedrag (per request, in deze volgorde):
1. Access token geldig (signature + exp) → **strippen** van het token en de refresh-header,
   headers toevoegen en doorgestuuren (`X-Household-Id`/`X-Household-Role` alleen als de
   claims ze dragen — een setup-sessie krijgt alleen `X-User-Id`):
   ```
   X-User-Id: <sub>
   X-Household-Id: <householdId>        (afwezig bij setup-sessie)
   X-Household-Role: <OWNER|MEMBER>     (afwezig bij setup-sessie)
   ```
2. Access token **verlopen** maar signature geldig → gateway roept intern
   `POST auth-service:8081/auth/refresh` met de claims + refresh-token
   (`householdId` is `null` bij een setup-sessie).
   - Succes → request wordt doorgestuurd mét de nieuwe claims; response krijgt headers:
     ```
     X-Access-Token: <nieuw access token>
     X-Refresh-Token: <nieuw refresh token>
     ```
     De app vervangt beide in zijn veilige opslag — geen extra call nodig.
   - Faal (`401`) → gateway antwoordt zelf `401` met de auth-service's `code`
     (`SESSION_EXPIRED` of `SESSION_COMPROMISED`). De app wist beide tokens en toont het login-scherm.
3. `POST /auth/refresh` is **niet** via de publieke route bereikbaar (alleen intern).

### 2.3 Tenancy-regels

- `householdId` staat op **elke** resource in elke service.
- Services ontvangen tenant-context **uitsluitend** via de gateway-headers (nooit uit de body).
- Buiten-jouw-huishouden = `404` (lekt niet dat de resource bestaat).
- `OWNER`-acties (huishouden verwijderen, owner-transfer) worden door de service zelf gecontroleerd
  op `X-Household-Role` + `X-User-Id` — de frontend mag knoppen verbergen, de backend beslist.
- Kindprofielen hebben **geen** account: geen tokens, geen `sub`; ze horen bij het huishouden en
  worden door alle leden beheerd. Ze tellen wél mee in aanwezigheid (roosters).

## 3. auth-service (`/auth`)

### Accounts & sessies

| Methode | Path | Omschrijving |
|---|---|---|
| POST | `/auth/register` | `{email, password}` → user (zonder huishoudenlidmaatschap). `409` bij bestaande e-mail. |
| POST | `/auth/login` | `{email, password}` → `{accessToken, refreshToken, user, households[]}`. **Exact 1** huishouden → tokens voor dat huishouden (`isCurrent=true`). **0 of 2+** → **setup-tokens** (zonder huishouden, §2.1) en `households[]` met `isCurrent=false` — de app vraagt dan of de user een huishouden aanmaakt (`POST /auth/households`), een uitnodiging accepteert (`POST /auth/invitations/accept`), of bij meerdere huishoudens er één kiest (`POST /auth/switch`). `401` bij onbekend e-mailadres of onjuist wachtwoord. |
| POST | `/auth/logout` | (auth) Invalideert de refresh-sessie van het actieve huishouden — of de **setup-sessie** als de user geen actief huishouden heeft. |
| DELETE | `/auth/account` | (auth, v0.1.20) Eigen account (de aanroeper zelf; tenant-context uit de gateway-header `X-User-Id`, nooit uit de body) definitief verwijderen. Alle regels worden vóórdat er iets wordt gewist gecheckt — bij een `409` is er **niets** veranderd: **`OWNER` van een huishouden met nog andere leden → `409 CONFLICT`** (eerst het eigenaarschap overdragen via `POST /auth/households/{id}/transfer-owner`; `details.households` = de namen van de betrokken huishoudens, de Nederlandse `message` wijst op de overdracht) · **`OWNER` van een huishouden *zonder* andere leden → dat huishouden wordt óók cascade-verwijderd** (zelfde cascade als `DELETE /auth/households/{id}`) · alle overige lidmaatschappen (MEMBER) worden beëindigd, de huishoudens zelf blijven bestaan · **alle** refresh-sessies van de user worden ingetrokken (elk huishouden + setup → het account is op elk apparaat uitgelogd) · openstaande wachtwoordreset-/e-mailwijzigingsmachtigingen worden opgeruimd en het account zelf wordt verwijderd (allergenen en te-avoid-producten verdwijnen mee). Retour `204` (geen body); onbekende user → `404`. |
| GET | `/auth/me` | (auth) Profiel incl. e-mail, `avatarRef`, allergenen (`allergens: [allergenId]` — masterlist-ids, §4), **te vermijden producten** `avoidProducts: [productId]` (v0.1.16 — **globale** product-ids uit `GET /recipes/products?scope=global`, §4; ondoorzichtig bewaard, net als allergenen) en optionele geboortedatum `birthDate` (`YYYY-MM-DD` of `null`). |
| PATCH | `/auth/me` | (auth) Naam / avatarRef / allergenen (`allergens: [allergenId]` — eenvoudige lijst met **masterlist-ids** uit `GET /recipes/allergens`; v0.1.14: "eigen allergieën" (`customText`) bestaan níét meer; `null` = ongewijzigd, `[]` = wissen) / **te vermijden producten** `avoidProducts: [productId]` (v0.1.16 — **globale** product-ids uit `GET /recipes/products?scope=global`, §4; dezelfde tri-state: `null`/ontbrend = ongewijzigd, `[]` = alle wissen; de ids worden ondoorzichtig bewaard en **niet** gevalideerd tegen recipe-service, zelfde conventie als `allergens`) / geboortedatum. **E-mail wijzigen zit hier níét meer in (v0.1.13)** — een adreswijziging verloopt uitsluitend via de verificatie-flow, zie "E-mailadres wijzigen" hieronder. `birthDate` (ISO `YYYY-MM-DD` als string): **`null`/ontbrend = ongewijzigd, `""` = wissen** (zelfde conventie als `name`/`avatarRef`); ongeldige datum → `400 VALIDATION_ERROR`. |
| POST | `/auth/me/password` | (auth) `{oldPassword, newPassword}` wachtwoord wijzigen. `400` `VALIDATION_ERROR` als nieuw = oud (zinloze wijziging). |
| GET | `/auth/households` | (auth) Huishoudens waarin de user lid is: `[{householdId, name, role, isCurrent}]` (lijst kan **leeg** zijn in de setup-fase; `isCurrent` is `false` als er geen actief huishouden is). |
| POST | `/auth/switch` | (auth) `{householdId}` → **nieuwe** token-pair voor dat huishouden (lidmaatschap vereist). Werk zowel vanuit een setup-sessie (kiezen uit meerdere) als vanuit een huishoudensgebonden sessie (terugschakelen). |

### Wachtwoord vergeten (e-mailflow)

> Beveiliging: de response van `/request` is **altijd identiek** — de server
> onthult nooit of het e-mailadres bestaat. Een reset-record is eenmalig,
> verlopen (TTL 1 uur) of gebruikt, en een succesvolle reset trekt **alle**
> sessies van de user in (op alle apparaten moet opnieuw ingelogd worden).
> De 6-cijferige code (v0.1.8) heeft **lage entropie** (10⁶ combinaties):
> ze is daarom nooit direct een machtiging, maar vormt samen met het
> e-mailadres de check waarmee de server een high-entropy token munt
> (zelfde machtigingsvorm als de link).

| Methode | Path | Omschrijving |
|---|---|---|
| POST | `/auth/password-reset/request` | (publiek) `{email}` → altijd `202` met dezelfde `message` (anti-lek). Alleen **als het adres bekend is**: reset-record (link-token 256-bit + 6-cijferige code, TTL 1 uur, in de DB alleen de SHA-256-hashes; een nieuw request vervangt het vorige) + e-mail via de **mail-service** (intern, §9) met de link `{BASE_URL}/reset-password/{token}`, een **QR-code van dezelfde link** (v0.1.6) en de **code** (v0.1.8). E-mail-falen laat het request niet mislukken (best-effort, zoals uitnodigingen). |
| POST | `/auth/password-reset/confirm` | (publiek) `{token, newPassword}` → `204`. De `token` is de link-token (deep link/QR) of de **gemitte code-token** (v0.1.8, retour van `verify-code`); beide worden op dezelfde manier gevalideerd. Regels: onbekend token → `404` · verlopen → `410 GONE` · al gebruikt → `409 CONFLICT` · wachtwoord <8 tekens → `400 VALIDATION_ERROR`. Succes = nieuw wachtwoord actief, record gebruikt, **alle refresh-sessies van de user ingetrokken**. De app logt daarna in met het nieuwe wachtwoord. |
| POST | `/auth/password-reset/verify-code` | (publiek, v0.1.8) `{email, code}`: de 6-cijferige code **én** het e-mailadres samen vormen de check. De server accepteert de code als ze geldig is en **tot dit adres hoort** (een code van een ander adres faalt met dezelfde `404` — géén leak). Retour `200` met de **gemitte token** (high-entropy) die de app voor `confirm` gebruikt. Fouten: lege code of <6 cijfers → `400 VALIDATION_ERROR` · onbekende code of code van ander adres → `404` · verlopen → `410 GONE` · al gebruikt → `409 CONFLICT`. |
| GET | `/auth/password-reset/{token}/status` | (publiek, v0.1.5, v0.1.9) Read-only statuscheck: `204` als de token geldig is — de token is de link-token (deep link/QR) **óf de gemitte code-token** (v0.1.9: beide worden herkend, zelfde regels als `confirm`). Fouten identiek aan `confirm`: onbekend → `404` · verlopen → `410 GONE` · al gebruikt → `409 CONFLICT` (zelfde Nederlandse `message`). **Geen body, geen effect** — de token wordt niet opgebruikt. De app valideert ermee de machtiging **vóórdat de gebruiker een nieuw wachtwoord intypt**. |

### E-mailadres wijzigen (v0.1.13)

> Beveiliging: de e-mail is de **login-identiteit** — een adreswijziging
> verloopt daarom uitsluitend via verificatie, nooit via `PATCH /auth/me`.
> De verificatie gaat naar het **nieuwe** adres: wie het nieuwe adres niet
> kan inlezen, kan het wijzigen niet afdwingen. In tegenstelling tot de
> reset-flow is er wél een **echte bestaan-check** op het nieuwe adres:
> het account staat er direct op dat het adres al in gebruik is
> (`409 CONFLICT`), zodat de user niet voor niets een code intypt.
> Een wijzigingsrecord is eenmalig, verlopen (TTL, config `auth.email-change.*`)
> of gebruikt, en in de DB alleen de **SHA-256-hashes** van de link-token
> én de 6-cijferige code. Een succesvolle bevestiging trekt **alle**
> refresh-sessies van de user in (op elk apparaat opnieuw inloggen —
> exact zoals bij de wachtwoord-reset). De 6-cijferige code heeft lage
> entropie: ze vormt samen met het nieuwe adres de check waarmee de
> server een high-entropy token munt (zelfde machtigingsvorm als de link).

| Methode | Path | Omschrijving |
|---|---|---|
| POST | `/auth/me/email-change` | (auth, v0.1.13) `{newEmail}` → aanvraag. Regels: eigen adres → `400 VALIDATION_ERROR` · adres al in gebruik → `409 CONFLICT` (bewuste afwijking van de anti-lek-regel van de reset-flow) · anders: wijzigingsrecord (link-token 256-bit + 6-cijferige code, TTL, in de DB alleen de SHA-256-hashes; een nieuw request vervangt het actieve record) + e-mail via de **mail-service** (intern, §9) met de link `{BASE_URL}/verify-email/{token}` én de **code**. Retour `202` met `message` (Nederlandse app-toonbare melding; e-mail-falen laat het request niet mislukken). |
| POST | `/auth/email-change/verify-code` | (publiek, v0.1.13) `{newEmail, code}`: de 6-cijferige code **én** het nieuwe e-mailadres samen vormen de check (zelfde binding-patroon als `password-reset/verify-code`, v0.1.8). De server accepteert de code als ze geldig is en **tot dit adres hoort** (code van ander adres → zelfde `404`, géén leak). Retour `200` met de **gemitte token** (high-entropy) die de app voor `confirm` gebruikt. Fouten: onbekende code of code van ander adres → `404 RESOURCE_NOT_FOUND` · al gebruikt → `409 CONFLICT` · verlopen → `410 GONE`. |
| POST | `/auth/email-change/confirm` | (publiek, v0.1.13) `{token}` → `204`. De `token` is de link-token (deep link `{BASE_URL}/verify-email/{token}`) óf de **gemitte code-token** (retour van `verify-code`); beide worden op dezelfde manier gevalideerd. Regels: onbekend token → `404` · verlopen → `410 GONE` · al gebruikt → `409 CONFLICT` · adres intussen al in gebruik (re-check op het moment van bevestiging) → `409 CONFLICT`. Succes = e-mailadres gewijzigd, record gebruikt, **alle refresh-sessies van de user ingetroken** (de e-mail is de login-identiteit → op elk apparaat opnieuw inloggen). |
| GET | `/auth/email-change/{token}/status` | (publiek, v0.1.13) Read-only statuscheck: `204` als de token geldig is — de token is de link-token **óf de gemitte code-token** (zelfde regels als `confirm`). Fouten identiek aan `confirm`: onbekend → `404` · verlopen → `410 GONE` · al gebruikt → `409 CONFLICT` (zelfde Nederlandse `message`). **Geen body, geen effect** — de token wordt niet opgebruikt. De app valideert ermee de machtiging **vóórdat de gebruiker bevestigt** (zelfde aanpak als `password-reset/{token}/status`, v0.1.5). |

### Huishouden & lidmaatschap

| Methode | Path | Omschrijving |
|---|---|---|
| POST | `/auth/households` | `{name}` → nieuw huishouden; aanmaker = `OWNER`. Retour = **login-payload** (zelfde vorm als `POST /auth/login`): tokens **voor het nieuwe huishouden**, `households[]` met `isCurrent=true` op het nieuwe — de app is na deze call klaar, geen aparte switch nodig. |
| GET | `/auth/households/{id}/members` | (lid) Leden: `[{userId, email, name, role, allergens, avoidProducts[], birthDate?, addedAt}]` (v0.1.26: `avoidProducts` toegevoegd — de te-voorkomende product-ids van het lid, zelfde conventie als `User.avoidProducts`; **v0.1.33: `birthDate?` (`YYYY-MM-DD` of `null`) toegevoegd** — de geboortedatum van het lid, zelfde bron als `User.birthDate`; de planning-service gebruikt hem voor verjaardag-bonus, §5) + `children: [{childId, name, birthDate?, allergens[], avoidProducts[], scheduleRef?}]`. |
| POST | `/auth/households/{id}/invitations` | (OWNER of MEMBER) `{email, note?}` → uitnodiging (link-token + 6-cijferige code, TTL 72h) + e-mail via de **mail-service** (intern, §9): deep-link `{BASE_URL}/invite/{token}`, **QR-code van die link** én de **code** (v0.1.17, zelfde opbouw als de reset-e-mail). In de DB alleen de SHA-256-hashes. Retour `{invitationId, email, expiresAt}`. |
| GET | `/auth/households/{id}/invitations` | (lid) Openstaande uitnodigingen. |
| DELETE | `/auth/households/{id}/invitations/{invId}` | (lid) Intrekken openstaande uitnodiging. |
| DELETE | `/auth/households/{id}/members/{userId}` | (OWNER, of zelf=uitloggen) Lid verwijderen. |
| POST | `/auth/households/{id}/transfer-owner` | (OWNER) `{toUserId}` → atomaire owner-overdracht; er is nooit een moment zonder OWNER. `409` als doel geen MEMBER is. |
| DELETE | `/auth/households/{id}` | (OWNER) Huishouden + al zijn data cascade verwijderen (de services worden via interne calls opgeroepen). |

### Uitnodigingsacceptatie (v0.1.17 — zelfde machtigingsvorm als de wachtwoord-reset)

De uitnodigings-e-mail bevat de deep-link `{BASE_URL}/invite/{token}` (én een **QR-code**
van diezelfde link) en een **6-cijferige code** — zelfde opbouw als de reset-e-mail
(v0.1.8: code + e-mailadres zijn samen de check; in de DB alleen SHA-256-hashes).
Acceptatie is **geauthenticeerd**: de aanroeper (gateway-header `X-User-Id`) wordt als
`MEMBER` aan het huishouden van de uitnodiging toegevoegd. De backend maakt **nooit**
een account aan — de app is vóór acceptatie altijd ingelogd (deep-link-flow: eerst
inloggen/registreren, daarna de link volgen; code-flow: de gebruiker is al ingelogd).

| Methode | Path | Body | Gedrag |
|---|---|---|---|
| POST | `/auth/invitations/accept` | `{token}` **óf** `{code, email}` | 1. **Machtiging opzoeken**: de link-token (deep-link/QR) óf de 6-cijferige code mét e-mailbinding — de code moet tot **dit** e-mailadres horen (code van ander adres → zelfde `404`, géén leak; zelfde regels als `password-reset/verify-code`). Geen veld, of onvolledige combinatie → `400 VALIDATION_ERROR`. 2. Onbekend/introkken → `404` · verlopen → `410 GONE` · al gebruikt → `409 CONFLICT`. 3. De **aanroeper** (`X-User-Id`) wordt als `MEMBER` lid van het huishouden — er wordt **géén account aangemaakt**; al lid → `409 CONFLICT`. **Retour: login-payload** (zelfde vorm als `POST /auth/login`, tokens voor het uitgenodigde huishouden), zodat de app direct doorgaat. |

### Kindprofielen (per huishouden, geen login)

| Methode | Path | Omschrijving |
|---|---|---|
| GET | `/auth/households/{id}/children` | (lid) Lijst kindprofielen: `[{childId, name, birthDate?, allergens[], avoidProducts[], scheduleRef?}]`. |
| POST | `/auth/households/{id}/children` | (lid) `{name, birthDate?, allergens[], avoidProducts[]?}` → kindprofiel. |
| PATCH | `/auth/households/{id}/children/{childId}` | (lid) Wijzigen: `{name?, birthDate?, allergens?, avoidProducts?, scheduleRef?}` — alleen meegestuurde velden worden gewijzigd. `allergens`/`avoidProducts`: `null` = ongewijzigd, `[]` = wissen (zelfde conventie als `User.allergens`/`User.avoidProducts`). |
| DELETE | `/auth/households/{id}/children/{childId}` | (lid) Verwijderen. |

### Allergen-masterlist

> Woont in **recipe-service** (voedseldomein), zie sectie 4 — `GET /recipes/allergens`.

## 4. recipe-service (`/recipes`) — MongoDB

### Modellen

```
Recipe {
  id, householdId?,            // null = globaal (alleen-lezen)
  name, description?,
  category?,                   // v0.1.26: recept-categorie-slug (zie note hieronder); null = niet gecategoriseerd
  photoRefs: [{ref, createdAt}], mainPhotoRef?,   // refs → file-service
  ingredients: [{productId?, customName?, quantity, unit}],   // productId → Product (§4)
  steps: [string],
  portions, prepMinutes?, cookMinutes?,
  createdAt, updatedAt
}                            // v0.1.31: 10 globale recepten ge-seed (alleen-lezen —
                               //   sinds v0.1.31 géén fork meer; vóór: 4, forkbaar),
                              //   met foto's op `files/public/recipes/{slug}.png`
RecipeRating {               // v0.1.31: huishoudens-rating op recepten (eigen én catalogus)
  id, householdId, recipeId,
  profileId,                 // userId | childId — vóór wie de rating geldt
  ratedByUserId,             // wie hem zette (ook anders bij "namens kind")
  value: 1..5, comment?,
  createdAt, updatedAt
}                               // uniek per (householdId, recipeId, profileId) —
                               //   herhaald raten = upsert (nooit een tweede record)
Allergen { id, name, examples: [string] }   // globale masterlist (ge-seed: EU-14)
Product {                    // productcatalogus (v0.1.15; vóór: CatalogItem in §6)
  id,                        // UUIDv4 (huishoud-eigen) — globale producten: deterministische UUID
  global: bool,              // true = ge-seed, alleen-lezen (householdId == null)
  householdId?,              // null = globaal; anders = huishoud-eigen (edit/deletable)
  name,
  category,                  // id van ProductCategory (masterlist hieronder)
  unit,                      // basis-eenheid (standaard voor recepten/voorraad)
  units?: [{name, baseAmount, baseUnit}],   // verpakkingsvarianten met conversie naar basis (bv. kaas: "pakje" = 250 gram = 10 sneetjes)
  allergens: [allergenId],   // EU-14-slugs (masterlist hieronder)
  photoRef?,                 // ref → file-service (globale: `files/public/catalog/{slug}.png`, ge-seed)
  storage?: {                // opslagregels = **voorstel** voor de vervaldatum in de UI
    preferred: KAST|IJSKAST|DIEPVRIEZER|ANDER,
    closed:  {locatietype: "EXP" | ISO-8601-duration},   // gesloten product, per locatie
    open?:   {locatietype: ISO-8601-duration}            // na openen, per locatie (ontbrend = géén open-toestand)
  },
  deleted: bool,             // soft-delete (alleen huishoud-eigen; globale producten worden niet gedeleted)
  createdAt, updatedAt
}
ProductCategory { id, name }   // globale masterlist (ge-seed: 8 categorieën, v0.1.31)
```

> **Allergen-ids zijn leesbare slugs** (bv. `gluten`, `sesam`, `melk`),
> géén UUIDs — bewuste uitzondering op §1: de masterlist is vast en
> ge-seed, en leesbare ids zijn deterministisch over omgevingen en
> mensleesbaar in profiel- en receptdata. `examples` = voorbeelden die de
> app als **tooltip** toont (bv. bij `noten`: "Amandel, Hazelnoot, …").

> **Recept-categorieën zijn vaste slugs (v0.1.31: 8 hoofdcategorieën;
> vóór: 5, v0.1.26)**:
> `ontbijt-brunch | lunch-broodjes | voorgerechten-hapjes | soepen-salades |
> hoofdgerechten | bijgerechten-sauzen | desserts-gebak | dranken-smoothies`
> — dezelfde rationale als de allergen-slugs (kleine, vaste, mensleesbare
> set; géén UUID). Onbekende slug bij het schrijven → `400 VALIDATION_ERROR`;
> `null` op een recept = niet gecategoriseerd. Niet te verwarren met de
> **product**-categorieën (`ProductCategory`, UUIDs) — die is de 8-tal
> ge-seedde masterlist voor producten (v0.1.31).

> **Storage-regels** (`Product.storage`, v0.1.15): `closed` = houdbaarheid
> van het **gesloten** product per locatietype, `open` = na **openen**.
> `"EXP"` = tot de fabrieksvervaldatum; ISO-8601-duration (bv. `P7D`,
> `PT24H`) = aftellen vanaf plaatsing (closed) resp. opening (open). De
> fabrieksvervaldatum geldt altijd als bovenlimiet:
> `effectiefVerval = min((open?openDatum:plaatsingsDatum) + duur, fabrieksverval)`.
> Een afwezig locatietype = "mag hier niet" (geen voorstel).
> **Ontdooien/herinvriezen hoort níét in de productdata** — dat is
> per-item-geschiedenis in de voorraad (§6), niet in de masterdata.

> **Product-ids (UUIDs) worden bij het schrijven nooit gevalideerd** tegen
> elkaar: profielen, recepten en voorraad slaan de id op als ondoorzichtig
> (zelfde conventie als allergenen); de app mapt id → naam via de
> catalogus-API. Eén lokale check wél: `category` bij
> `POST /recipes/products` moet een bestaande masterlist-categorie zijn
> (anders `400 VALIDATION_ERROR`).

| Methode | Path | Omschrijving |
|---|---|---|
| GET | `/recipes/allergens` | (auth) Allergen-masterlist voor UI-dropdowns, ge-seed EU-14 in de catalogusvolgorde. `[{id, name, examples[]}]` |
| GET | `/recipes/catalog` | (auth) Globale (gezeede) receptencatalogus; `?search=&category=&page=&size=` — `category` = recept-categorie-slug (§4 note; v0.1.28), ongeldige slug → `400 VALIDATION_ERROR` (`details.category`) |
| GET | `/recipes` | (lid) Huishoudrecepten; `?search=&category=&page=&size=&sort=createdAt,name` — `category` = recept-categorie-slug (§4 note; v0.1.28), ongeldige slug → `400 VALIDATION_ERROR` (`details.category`) |
| GET | `/recipes/{id}` | (lid; globaal ook via catalog) Recept inclusief ingredienten. |
| POST | `/recipes` | (lid) Nieuw huishoudrecept; `category?` = recept-categorie-slug (§4 note) of weggelaten; ongeldige slug → `400 VALIDATION_ERROR`. |
| PATCH | `/recipes/{id}` | (lid, eigen recept) Wijzigen; tri-state: `null` = ongewijzigd, `""` = wissen (string-velden, incl. `category`), lege lijst = wissen alle elementen (`ingredients`, `steps`), `0` = wissen (`prepMinutes`, `cookMinutes`); ongeldige waarde (leeg `name`, `portions` < 1, negatieve minuten, ongeldige `category`-slug) → `400 VALIDATION_ERROR`. Globaal recept → `404` (alleen-lezen). Foto-galerij wijzigt hier **niet** — die is via `PUT /recipes/{id}/photos`. |
| DELETE | `/recipes/{id}` | (lid, eigen recept) Verwijderen (foto's blijven in storage tot GC). |
| PUT | `/recipes/{id}/photos` | (lid) `{photoRefs, mainPhotoRef}` galerij bijwerken (na upload via file-service). |

#### Beoordelingen (v0.1.31 — eigen én globale recepten)

```
RateRecipeRequest { value: 1..5, comment?, forProfileId? }   // forProfileId = userId|childId (namens kind); weggelaten = jezelf
```

| Methode | Path | Omschrijving |
|---|---|---|
| POST | `/recipes/{id}/ratings` | (lid) Beoordeling zetten/updaten (eigen of globaal recept). Body `{value, comment?, forProfileId?}`; `forProfileId` = kindprofiel (gevalideerd tegen `GET /auth/households/{id}/children`, anders `404`) of weggelaten = jezelf. **Uniek per (huishouden, recept, profiel)** — herhaal = upsert. `400 VALIDATION_ERROR` op `value` buiten 1..5. |
| GET | `/recipes/{id}/ratings` | (lid) Alle beoordelingen van dit recept in dit huishouden `[{...RecipeRating}]`. |
| GET | `/recipes/{id}/ratings/average` | (lid) `{average (0..5, 1 decimaal), count}` — `average: 0` bij géén ratings. |
| DELETE | `/recipes/{id}/ratings?profileId=` | (lid) Verwijderen voor het profiel → `204`; afwezig/profiel zonder rating → `404`. |

#### Productcatalogus (v0.1.15; vóór: `CatalogItem` + `GET /stock/catalog` in §6)

```
ProductPage = { content: [Product], totalElements, totalPages, page, size }   // §1
```

| Methode | Path | Omschrijving |
|---|---|---|
| GET | `/recipes/products?search=&category=&scope=&page=&size=` | (auth) Productcatalogus: **globale + eigen huishoud-producten** (soft-gedelete uitgesloten). `category` = ProductCategory-id; `search` = case-insensitieve naam-match; **`scope=global`** = uitsluitend globale producten, **`scope=household`** = uitsluitend eigen huishoud-producten (v0.1.16; onbekende waarde → `400 VALIDATION_ERROR` — de pagina-aantallen blijven zo correct voor een scoped picker; het profiel heeft géén `householdId`, dus de "te vermijden producten"-picker stuurt altijd `scope=global`). Zonder `X-Household-Id` = alleen globale. |
| POST | `/recipes/products` | (lid) Nieuw **huishoud-eigen** product: `{name, category, unit, units?, allergens?, photoRef?, storage?}` (`householdId` alleen via header). Onbekende `category` → `400 VALIDATION_ERROR`. |
| GET | `/recipes/products/{id}` | (auth) Één product (globaal of eigen huishouden; andermans/niet-bestaand → `404`, anti-lek). |
| PATCH | `/recipes/products/{id}` | (lid, **eigen** product) Wijzigen; tri-state: `null` = ongewijzigd, `""` = wissen (string-velden), lege lijst/map = wissen alle elementen. Globaal product → `404` (alleen-lezen). |
| DELETE | `/recipes/products/{id}` | (lid, **eigen** product) **Soft-delete** (`deleted: true`; opgeslagen referenties — profiel, recepten, voorraad — drijven niet). Globaal product → `404`. |
| GET | `/recipes/product-categories` | (auth) Categorie-masterlist `[{id, name}]` (ge-seed: 8 categorieën, v0.1.31) — voor snelle filter/picker in de app. |

## 5. planning-service (`/planning`) — Postgres

### Modellen

```
Meal {
  id, householdId,
  date (LocalDate),
  recipeId, recipeSnapshotName,          // snapshot = naam op het moment van plannen
  type: MAIN | DESSERT,                  // hoofdgerecht óf dessert — uniek per (householdId, date, type)
  createdAt, updatedAt
}
DayPresence {
  householdId, date (LocalDate),
  absentProfileIds: [userId|childId]     // alleen de AFWEZIGEN; géén rij = iedereen aanwezig
}
ShoppingListItem {         // boodschappenlijst (v0.1.34)
  id, householdId,
  name (1–100),
  quantity?, unit?,         // optioneel aantal + eenheid (zelfde conventie als §6, v0.1.32)
  checked,                  // afgevinkt door iemand in het huishouden
  checkedBy?,               // profiel-id (userId óf childId) die het laatste vinkte;
                            // null = nog niet (opnieuw) afgevinkt
  addedBy,                  // profiel-id van wie het item (her)toevoegde
  createdAt, updatedAt
}
```

> **Vanaf v0.1.33 is de planning-service operationeel** voor: weekoverzicht,
> maaltijden (hoofd + dessert) per dag, **aanwezigheid per dag**,
> **gerangschikte receptenvoorstellen** en het **weekmenu**
> (deterministische generator + `apply`). **Vanaf v0.1.34** ook: de
> **boodschappenlijst** (CRUD + **SSE-live-sync, §11**) en de
> **missing-items-flow** (ontbrekende ingrediënten uit de geplande week +
> voorraad, in 1 tap op de lijst). De overige §5-endpoints — kookstatussen
> (`start-cooking`/`complete`), meal-ratings, **roosters** en `leftovers` —
> blijven **gecontracteerd maar niet-geïmplementeerd** en komen in latere
> releases; tot die tijd leverden ze vóór v0.1.33 `404`. **Vanaf v0.1.38 is
> het verleden alleen-lezen:** maaltijden op een dag vóór vandaag kunnen
> niet meer gepland, gewijzigd of verwijderd worden (`400
> VALIDATION_ERROR`); lezen (weekoverzicht, missing-items) en aanwezigheid
> bijsturen blijven wél mogelijk, en het recept beoordeelen gaat via
> recipe-service (§4) en is dus onbeperkt in de tijd.

| Methode | Path | Omschrijving |
|---|---|---|
| GET | `/planning/week?from=YYYY-MM-DD` | (lid) Weekoverzicht (7 dagen vanaf `from`, default = eerstvolgende maandag): `{from, days: [{date, main?, dessert?, birthday: [profileId], birthdayAbsent: bool, present: [profileId], absent: [profileId]}]}` — `main`/`dessert` = de geplande `Meal` (`recipeId`, `recipeSnapshotName`, `type`) of `null`; `birthday` = de profielen met verjaardag op die dag; `birthdayAbsent` = `true` als **minstens één** van die jarigen die dag afwezig staat; `present`/`absent` afgeleid van `DayPresence` (present = alle profielen minus afwezig). |
| POST | `/planning/meals` | (lid) `{date, recipeId, type: MAIN\|DESSERT}` → maaltijd plannen. Het recept moet van **dit** huishouden óf globaal zijn (anders `404 RESOURCE_NOT_FOUND`). Al een maaltijd met hetzelfde `type` op die dag → `409 CONFLICT`. **`date` vóór vandaag → `400 VALIDATION_ERROR`** (verleden is alleen-lezen, v0.1.38). Retour = de aangemaakte `Meal`. |
| PATCH | `/planning/meals/{id}` | (lid) `{date?, recipeId?}` — dag verplaatsen en/of recept wijzigen (alleen meegegeven velden; recept-`404`/dubbel-`409` zoals bij `POST`). **Maaltijd op een verleden-dag óf `date` vóór vandaag → `400 VALIDATION_ERROR`** (v0.1.38). Retour = de bijgewerkte `Meal`. |
| DELETE | `/planning/meals/{id}` | (lid) Verwijderen → `204`. **Maaltijd op een verleden-dag → `400 VALIDATION_ERROR`** (v0.1.38). |
| GET | `/planning/suggestions?date=YYYY-MM-DD&type=MAIN\|DESSERT` | (lid) De **picker**: de veiligheidsgefilterde recepten voor die dag, gerangschikt (zie "Weekmenu" voor de filter + scoring): `[{recipeId, name, score?, warnings[]}]`. `type` verplicht: `DESSERT` = alleen recept-categorie `desserts-gebak`; `MAIN` = alles **behalve** `desserts-gebak`. `score` = gewogen gemiddelde van de ratings van de **aanwezige** profielen die dag (verjaardag ×2); `score: null` = geen enkele aanwezige heeft gerateerd (neutraal). `warnings` bij een onbekend ingrediënt (niet controleerbaar, zie "Weekmenu"). |
| GET | `/planning/presence?from=YYYY-MM-DD&to=YYYY-MM-DD` | (lid) Per dag in het venster: `{date, absent: [profileId]}` (alleen expliciet afwezig; leeg = iedereen aanwezig). |
| PATCH | `/planning/presence/{date}` | (lid) `{absentProfileIds: [profileId]}` — **volledige vervanging** voor die dag (`[]` = iedereen aanwezig). Ieder id moet lid **óf** kind zijn (auth-service), anders `404 RESOURCE_NOT_FOUND`. Retour = `{date, absent: [...]}`. |
| POST | `/planning/week-menu` | (lid) **Weekmenu genereren** (deterministisch, AI-vrij, werkt zonder LLM-instelling): `{from?}` (default eerstvolgende maandag). Zie de uitleg "Weekmenu" hieronder. Retour = `WeekMenuProposal` (één `main` + eventueel één `dessert` per dag, **niet opgeslagen**). |
| POST | `/planning/week-menu/apply` | (lid) Het voorstel opslaan: `{from, days: [{date, recipeId, type}]}`. Het 7-daags venster `[from … from+6]` wordt **atoom** vervangen door de meegegeven maaltijden (bestaande maaltijden in dat venster worden eerst verwijderd). Elke `recipeId` moet van dit huishouden óf globaal zijn — één `404` = **niets** gewijzigd. **`from` vóór vandaag → `400 VALIDATION_ERROR`** (verleden is alleen-lezen, v0.1.38). Retour = `{from, meals: [Meal]}`. |

#### Boodschappenlijst (v0.1.34)

Elk huishouden heeft **één gezamenlijke** boodschappenlijst — elk lid mag
items toevoegen, wijzigen, afvinken en verwijderen (géén OWNER-grenzen).
Elke mutatie broadcast een **SSE-event** naar alle openstaande
`/planning/shoppinglist/events`-streams van het huishouden (§11), zodat
iedereen live ziet wat er gebeurt.

> **Duplikaat-rijen zijn toegestaan** (een echt boodschappenlijstje —
> bv. "melk" twee keer, voor twee verschillende momenten). De server
> deelt niet; `from-missing` voegt wél nooit een item toe dat al
> **ongevinkt** op de lijst staat (zelfde naam, case-insensitief).
> Server-retour-volgorde = `createdAt` (oudste eerst); de app mag
> zelf sorteren (gecheckte items naar beneden).

| Methode | Path | Omschrijving |
|---|---|---|
| GET | `/planning/shoppinglist` | (lid) De volledige lijst: `{items: [ShoppingListItem]}` (in `createdAt`-volgorde). **Dit is ook de re-sync-bron** bij stream-herstel (§11). |
| POST | `/planning/shoppinglist` | (lid) `{name (1–100), quantity? (getal > 0), unit?}` → `201` + het item. `quantity` zonder `unit` → `400 VALIDATION_ERROR`. `checked` start op `false`, `addedBy` = de aanroeper (uit `X-User-Id`). SSE: `item-added`. |
| PATCH | `/planning/shoppinglist/{id}` | (lid) Alleen meegegeven velden: `{name?, quantity?, unit?, checked?}`. `checked: true` → `checkedBy` = de aanroeper; `checked: false` → `checkedBy` = `null` (ontvinken). Retour = het bijgewerkte item. SSE: `item-changed`. Item buiten dit huishouden → `404`. |
| DELETE | `/planning/shoppinglist/{id}` | (lid) Verwijderen → `204`. SSE: `item-removed` `{id, name}`. |
| DELETE | `/planning/shoppinglist` | (lid) **Alles wissen** (ook al afgevatte rijen) → `204`. SSE: `list-cleared` `{}`. |
| GET | `/planning/shoppinglist/events` | (lid) **SSE-stream** — zie §11. |

#### Missing-items — `GET /planning/missing-items` + `POST /planning/shoppinglist/from-missing` (v0.1.34)

"Ontbreekt er iets voor de geplande week?" — de server berekent per
geplande maaltijd (MAIN + DESSERT) in het 7-daags venster
`[from … from+6]` (default `from` = eerstvolgende maandag, zelfde
default als het weekmenu) welk ingrediënt tekortkvalt op de voorraad,
en levert de tekorten als boodschappenitems.

**Berekening (server-side):**
- **Vereist** = de ingrediënten van de geplande recepten: per
  ingrediënt `quantity` in de recepteenheid (v0.1.32-conventie: getal +
  eenheid). **Geen porties-schaling**: een `Meal` kent geen
  porties-veld, dus de opgeslagen recept-hoeveelheid telt.
- **Beschikbaar** = de som over alle voorraad-items (ook Inname) met
  dezelfde `productId` **én** een `unit` die op de recepteenheid slaat
  (case-insensitief — zelfde unit-match-regel als `consume`/`split`,
  §6). Items met een andere eenheid tellen **niet** mee (geen
  omrekening; de app voert één statische eenheid per item).
- **Tekort** → item met `name` = de productnaam,
  `quantity = vereist − beschikbaar` (geruimd, dus nooit ≤ 0) en
  `unit` = de recepteenheid.
- Ingrediënt met `customName` **zonder** `productId` is niet te
  matchen met de voorraad: het wordt **wel meegenomen** met de ruwe
  recept-hoeveelheid (zelfde zelfdeveilig-filosofie als de
  weekmenu-filter: liever dubbel kopen dan tekortkopen).
- **Te vermijden producten:** een product dat op de `avoidProducts`-
  lijst staat van **minstens één profiel** (leden én kinderen) van het
  huishouden krijgt `avoidedBy: [profileId]` (niet per aanwezigheid —
  het is een permanent dieetkenmerk; Feature 27). De app toont dat als
  waarschuwing bij het item ("vermijdt door 1 profiel") zodat het
  huishouden bewust kiest.
- Geen maaltijden in het venster → `items: []` (geen fout).

| Methode | Path | Omschrijving |
|---|---|---|
| GET | `/planning/missing-items?from=YYYY-MM-DD` | (lid) De berekening (boven): `{from, mealsCount, items: [{name, quantity, unit, avoidedBy[]}], unavailable: bool}` — `mealsCount` = het aantal geplande maaltijden in het venster (context voor de app); `unavailable: true` als de voorraad of recepten niet te raadplegen zijn (502-equivalent — de app toont dan een hint, geen items). |
| POST | `/planning/shoppinglist/from-missing` | (lid) `{from?}` — zelfde berekening, maar **toevoegt** de items aan de boodschappenlijst. Items die al **ongevinkt** op de lijst staan (zelfde `name`, case-insensitief) worden overgeslagen. Retour `{added: [ShoppingListItem], skipped: n}`. SSE: per toegevoegd item `item-added`. |

**Fouten** (boodschappenlijst + missing-items):

| HTTP | `code` | Betekenis |
|---|---|---|
| 400 | `VALIDATION_ERROR` | `name` leeg/>100, `quantity ≤ 0`, `quantity` zonder `unit`, ongeldige `from` |
| 404 | `RESOURCE_NOT_FOUND` | Item (PATCH/DELETE) buiten dit huishouden |
| 502 | `CONTEXT_UNAVAILABLE` | stock-service of recipe-service onbereikbaar bij de missing-items-berekening |

#### Weekmenu — `POST /planning/week-menu` (v0.1.33)

De generator is **veiligheid-voór-keur**: eerst de strikte filter, dan pas de
scoring. Een onveilig recept komt nooit in het voorstel.

1. **Kandidaten** = alle recepten van het huishouden **plus** de globale
   catalogus (`GET /recipes` + `GET /recipes/catalog`).
2. **Strikte veiligheidsfilter (per dag, op aanwezigen):** een recept wordt op
   dag *d* uitgesloten als het **één** ingrediënt bevat waarvoor geldt —
   berekend over **alle aanwezig** profielen (leden én kinderen) op die dag:
   - het product staat op de `avoidProducts`-lijst van een van hen, of
   - het product bevat een allergeen dat een van hen als allergie heeft.

   Ingrediënt met `customName` **zonder** `productId` is niet controleerbaar:
   het recept blijft **wel** toegelaten, maar de dag krijgt een `warnings`-entry
   (`"niet controleerbaar op allergenen"`).
3. **Scoring:** `score` = gewogen gemiddelde van de **recept-ratings**
   (API.md §4, `GET /recipes/{id}/ratings`) van de aanwezige profielen die
   dag die het recept hebben beoordeeld; een profiel zonder rating telt
   **niet** mee (neutraal, trekt niet omlaag). De **jarige** van de dag
   (profiel met `birthDate`-maand/dag = die dag, **aanwezig**) weegt **×2**
   (config `planning.birthday-weight`, default `2`). Geen enkel aanwezige
   heeft gerateerd → `score: null`.
4. **Variëteit:** bij het selecteren per dag wordt een reeds in de week
   gepland recept beboet (config `planning.variety-penalty`, default `3`) zodat
   geen 7× hetzelfde gerecht; rangschikking per dag blijft op `score`
   (daarom is `score` in de retour het pure rating-gemiddelde).
5. **Dessert:** alleen op een dag met **minstens één verjaardag** wordt een
   dessert voorgesteld (uit categorie `desserts-gebak`, zelf strikt-gefilterd).
   `birthdayAbsent` = `true` als de jarige die dag **afwezig** staat — de app
   stelt de gebruiker dan de vraag "alsnog een dessert?" (zie frontend).
6. **Geen veilig recept op een dag** → `main: null` + `warnings` met de reden;
   de app toont dan een hint (bv. "recept genereren").

Retour `WeekMenuProposal`:

```
WeekMenuProposal {
  from,                       // eerste dag (LocalDate)
  safeCount,                  // unieke recepten die de strikte filter halen (unie over alle profielen)
  excludedCount,              // unieke recepten uitgesloten om allergenen/te-voorkomende (unie over alle profielen)
  days: [{
    date,
    birthday: [profileId],        // profielen met verjaardag op die dag (leeg mag)
    birthdayAbsent: bool,         // true = minstens één jarige staat die dag op de afwezig-lijst
    main:    {recipeId, name, score?, warnings[] } | null,
    dessert: {recipeId, name, score?, warnings[] } | null
  }]
}
```

| HTTP | `code` | Betekenis |
|---|---|---|
| 400 | `VALIDATION_ERROR` | Ongeldige `from`/`type` |
| 404 | `RESOURCE_NOT_FOUND` | Recept (bij `meals`/`apply`) of profiel (bij `presence`) buiten dit huishouden |
| 409 | `CONFLICT` | Dubbele maaltijd (zelfde `date` + `type`) |
| 502 | `CONTEXT_UNAVAILABLE` | auth-service (leden/kinderen) of recipe-service (recepten/producten/ratings) onbereikbaar |

> **Internal (niet via gateway routeerbaar):**
>
> | Methode | Path | Omschrijving |
> |---|---|---|
> | POST | `/internal/week-menu` | (door ai-service) Zelfde deterministische motor, maar retour = **per-dag kandidatenlijsten** (veilig + gescored, hoogste eerst) zodat de LLM uitsluitend onder de veilige opties kiest: `{from, safeCount, excludedCount, days: [{date, birthday, birthdayAbsent, present, absent, main: [{recipeId,name,score?,warnings[]}], dessert: [...]}]}` — `safeCount`/`excludedCount` = dezelfde unie-over-alle-profielen-cijfers als in `WeekMenuProposal` (§5), zodat de ai-service haar §8-retour 1-op-1 even van vorm kan maken. `X-User-Id` + `X-Household-Id` vereist. Níét via de gateway routeerbaar (de gateway kent alleen `/planning/**`). |
> | DELETE | `/internal/households/{id}` | (door auth-service) Cascade bij `DELETE /auth/households/{id}` (§3): alle maaltijden + aanwezigheid + **boodschappenlijst** (v0.1.34) van het huishouden. `X-User-Id` vereist; `204`. Níét via de gateway routeerbaar. |

## 6. stock-service (`/stock`) — Postgres

### Modellen

```
StorageLocation {        // per tenant
  id, householdId, type: IJSKAST|DIEPVRIEZER|KAST|ANDER, name, physicalLocation
}
InventoryItem {          // per tenant
  id, householdId, locationId?,      // null = Inname (staging): nog geen locatie toegewezen (v0.1.18)
  productId?,                        // verwijst naar Product (§4, v0.1.15; vóór: CatalogItem hier)
  customName?,                      // óf: eigen (huishoud-privé) item
  unit,                             // statische eenheid van het item ("gram", "stuk", "liter", …)
                                    // (v0.1.32; vóór: customUnit — alleen bij eigen items)
  quantity,                         // numerieke hoeveelheid (double > 0) in `unit` (v0.1.32;
                                    // vóór: vrije tekst quantityText — de server rekende niet mee)
  expiresAt?,                        // vervaldatum (LocalDate)
  source: null | {type: PREPARED_MEAL, mealId, recipeId}   // restjes-herkomst
  createdAt
  // Voedselveiligheid (v0.1.29):
  thawed,                            // bool (default false) — "ontdooide": true zodra het item uit een
                                     // DIEPVRIEZER-locatie verplaatst is (automatisch door de server);
                                     // de user kan het weer op false forceren (override)
  openedAt?,                         // LocalDate — datum waarop het product geopend is (user-actie);
                                     // null = nog niet als geopend gemarkeerd
  placedAt                           // Instant — sinds wanneer het item in zijn huidige locatie/Inname
                                     // ligt (automatisch bijgewerkt door de server bij elke wissel)
}
DiscardStats {           // per tenant (v0.1.35) — Home-dashboard-stats "weggegooid & verlopen"
  week:   Period,          // laatste 7 dagen
  month:  Period,          // laatste 30 dagen
  year:   Period           // laatste 365 dagen
}
DiscardStats.Period {    // (v0.1.35)
  expired,                 // aantal items dat al VERLOPEN was op het moment van verwijderen
  discarded                // aantal items dat (nog) NIET verlopen was (weggegooid)
}
```

**Discard-log (v0.1.35):** elk `DELETE /stock/inventory/{id}` registreert een
discard-logregel (naam, hoeveelheid en eenheid op het moment van verwijderen +
reden). De classificatie is **automatisch**: de vervaldatum ligt vóór de dag
van verwijderen → `expired` (verlopen); anders → `discarded` (weggegooid).
`consume` (gebruiken tijdens het koken) logt **niet** — verbruiken is géén
afval. Een item telt 1, ongeacht de hoeveelheid. De cascade bij
`DELETE /auth/households/{id}` wist de logregels mee (§3).

**Fysieke locatie + unieke identiteit (v0.1.19):** `type` is een **label**
(ijskast, vriezer, kast, …) en `name` de naam van het toestel ("koelkast",
"vriezer", …). Het veld `physicalLocation` is de **fysieke ruimte** waarin het
toestel staat ("keuken", "gang", "bijkeuken", …) — zo kun je meerdere toestellen
van hetzelfde type in verschillende ruimtes aanhouden. **Unieke identiteit:**
de combinatie `(name, physicalLocation)` is per huishouden uniek
(case-insensitief). Dezelfde **naam** mag wél in een **andere** ruimte, maar in
dezelfde ruimte niet — een dubbel wordt afgewezen met `409 CONFLICT`.
`physicalLocation` is **verplicht** bij `POST`; bij `PATCH` is het optioneel
(alleen meegegeven velden) maar elke mutatie van `name` óf `physicalLocation`
wordt opnieuw getoetst tegen deze regel. De server toetst case-insensitief en
houdt ook een DB-unique-index `(household_id, name, physical_location)` aan als
race-afvanger (concurrente exacte dupes → `409`).

**Inname / staging (v0.1.18):** items die nog géén opslaglocatie hebben
(`locationId = null`) liggen in de **Inname** — bijv. net uit de winkel,
nog niet weggezet. De Inname is géén extra entiteit: het is de toestand
van het item, en er is géén systeem-locatie in de DB. Flow:
quick-add zonder locatie → Inname → sorteren (`PATCH` met `locationId`) →
weggezet; terugbrengen met `PATCH {staged: true}`.

**Voedselveiligheid (v0.1.29):**

- **Ontdooien (thaw):** een item dat **uit** een `DIEPVRIEZER`-locatie
  verplaatst wordt (`PATCH locationId`, `PATCH staged: true`, of `split`)
  krijgt automatisch `thawed = true`. Het is dan **ontdooide** — en mag
  alleen nog in de vriezer na expliciete bevestiging (zie onder).
  `consume` raakt `thawed` **niet** aan: 250 g wegnemen uit 1 kg bevrozen
  laat de overgebleven 750 g bevrozen achter.
- **Refreeze-regel:** verplaatsen **naar** een `DIEPVRIEZER`-locatie terwijl
  `thawed = true` → `409 REFREEZE_CONFIRMATION_REQUIRED` (zie §1.1). Met
  `confirmRefreeze: true` in dezelfde call is het toegestaan (`thawed` blijft
  `true` als historie). Een nog niet ontdooide (frisse) item mag gewoon
  in de vriezer.
- **Restjes-default:** `POST /stock/inventory` met `source.type =
  PREPARED_MEAL` en **geen** `expiresAt` → de server vult het verval in
  op basis van de (doel)locatietype: koelkast/Inname **+3d**, vriezer
  **+90d**, kast/ander **+2d** (config `stock.leftovers-default-days.*`).
  Een expliciete `expiresAt` wint altijd. Dit geldt voor álle aanmaakpaden
  (ook de interne `POST /planning/leftovers`, §5).

**Geopend bij deels verplaatsen/splitsen (v0.1.30):**

- Een item dat **deels verplaatst** of **gesplitst** is, is per definitie
  **aangebroken**: het krijgt `openedAt = vandaag` als het nog níét geopend
  was. De **eerste openingsdatum blijft staan** — een bestaande `openedAt`
  wordt nooit overschreven of gereset.
- **Splitsen** (`POST …/split`) geldt altijd: het originele item en het
  nieuwe stuk (zelfde product) zijn beide geopend met dezelfde datum.
- **Deels verplaatsen** = `PATCH` met een locatie-wissel (`locationId`
  óf `staged: true`) **én** een nieuwe `quantity` (v0.1.32; een deel is
  weggenomen). Een **volledige** verplaatsing (hoeveelheid ongewijzigd)
  raakt de status níét aan — een verzegeld item mag verhuizen.
- `consume` raakt `openedAt` niet aan (bestaand gedrag: verbruiken is
  geen aanbreken; "geopend markeren" blijft een expliciete user-actie).

| Methode | Path | Omschrijving |
|---|---|---|
| GET | `/stock/locations` | (lid) Opslaglocaties, gesorteerd op fysieke locatie, daarna naam. |
| POST | `/stock/locations` | (lid) `{type, name, physicalLocation}` — alle drie verplicht. `409 CONFLICT` als `(name, physicalLocation)` in dit huishouden al bestaat (case-insensitief; dezelfde naam in een andere ruimte mag wél, v0.1.19). |
| PATCH | `/stock/locations/{id}` | (lid) Wijzigen (alleen meegegeven velden: `name?`, `type?`, `physicalLocation?`). Elke mutatie van `name` óf `physicalLocation` wordt opnieuw getoetst tegen de unieke-regel → `409` bij een dubbel. |
| DELETE | `/stock/locations/{id}` | (lid) Verwijderen (alleen als leeg, anders `409`). |
| GET | `/stock/inventory?locationId=&staged=&expiringWithin=&search=` | (lid) Voorraad; filters: `locationId` = items op die locatie, `staged=true\|false` = alleen Inname / alleen weggezet (v0.1.18), `expiringWithin=N` = verval binnen N dagen (ook al verlopen), `search` = tekst in `customName`, `unit` of het getal van `quantity` (v0.1.32; case-insensitief). Sortering: snelst verlopend eerst (zonder verval achteraan), daarna nieuwste eerst. |
| POST | `/stock/inventory` | (lid) `{locationId?, productId? \| customName?, quantity, unit, expiresAt?, source?, thawed?, openedAt?}` — `locationId` optioneel: afwezig = Inname (v0.1.18); aangegeven moet het een locatie van dit huishouden zijn, anders `404`. Exact één van `productId` óf `customName` (`400`). **Hoeveelheid (v0.1.32):** `quantity` (getal > 0) + `unit` (statisch per item — de basis-eenheid van het product of een eigen eenheid) verplicht (`400`). **Restjes-default (v0.1.29):** `source.type = PREPARED_MEAL` + `expiresAt` afwezig → verval = vandaag + per locatietype (koelkast/Inname +3d, vriezer +90d, kast/ander +2d). |
| PATCH | `/stock/inventory/{id}` | (lid) Aantal/locatie/verval/thaw-status wijzigen (alleen meegegeven velden): `{locationId?, staged?, quantity?, expiresAt?, thawed?, openedAt?, confirmRefreeze?}` — `staged: true` brengt het item terug naar de Inname (wint van `locationId`); `locationId` moet van dit huishouden zijn, anders `404`. `quantity` (v0.1.32) = de **nieuwe totale** hoeveelheid (getal > 0, `400` bij ≤ 0; afwezig = ongewijzigd). **Thaw (v0.1.29):** verplaatsen **uit** een `DIEPVRIEZER`-locatie zet `thawed = true` (automatisch); `thawed: false` in de body = user-override (wint). Verplaatsen **naar** een `DIEPVRIEZER`-locatie met `thawed = true` en **zonder** `confirmRefreeze: true` → `409 REFREEZE_CONFIRMATION_REQUIRED` (met `confirmRefreeze: true` toegestaan). **Geopend (v0.1.30):** locatie-wissel **en** een nieuwe `quantity` = deels verplaatst = aangebroken → `openedAt = vandaag` als het nog níét geopend was (bestaande `openedAt` blijft staan); volledige verplaatsing (zonder `quantity`) raakt `openedAt` níét aan. |
| DELETE | `/stock/inventory/{id}` | (lid) Verwijderen. **v0.1.35:** registreert een discard-log (zie boven) — `expired` als de vervaldatum al was verstreken, anders `discarded`; telt mee in `/discard-stats`. |
| POST | `/stock/inventory/{id}/consume` | (lid) `{usedQuantity?, usedUnit?}` — boeking tijdens kookflow. Zonder `usedQuantity` = **volledig** verbruiken (item verdwijnt, `204`). Met `usedQuantity` (v0.1.32) = **deels** verbruiken: het veld is <b>wat je gebruikt hebt</b> (getal > 0) — de <b>server trekt af</b> (`rest = quantity − usedQuantity`): rest ≤ 0 → item verdwijnt (`204`); meer gebruikt dan er was → `400`. `usedUnit` optioneel: indien aanwezig moet hij op de `unit` van het item slaan (case-insensitief), anders `400`. Raakt `thawed` én locatie **niet** aan (v0.1.29: de rest ligt waar het al lag). |
| POST | `/stock/inventory/{id}/split` | (lid, v0.1.29; structuurde hoeveelheid v0.1.32) Een deel van het item afsplitsen als **nieuw** item (bv. "250 g wegnemen uit 1 kg"): `{splitQuantity, splitUnit?, locationId?, confirmRefreeze?}` — de client stuurt alleen het **nieuwe** stuk: `splitQuantity` (getal > 0, `400` bij afwezig/≤ 0) = wat het nieuwe item krijgt; de <b>server trekt af</b> — het originele item houdt `quantity − splitQuantity` (rest ≤ 0 → `400`, een volledige verplaatsing hoort bij `PATCH`). `splitUnit` optioneel: indien aanwezig moet hij op de `unit` van het item slaan (case-insensitief), anders `400`. Het originele item blijft op z'n locatie; het nieuwe item krijgt `splitQuantity` (+ dezelfde `unit`), de aangegeven `locationId` (afwezig = Inname, moet van dit huishouden zijn anders `404`) en erfde naam/product/expiry/`openedAt`/`source`. **Thaw:** het stuk is `thawed` als het origineel dat al was, óf het uit een `DIEPVRIEZER`-locatie gehaald is en níét in een vriezer gaat; plaatsing in een vriezer met `thawed = true` + zonder `confirmRefreeze: true` → `409 REFREEZE_CONFIRMATION_REQUIRED`. **Geopend (v0.1.30):** splitsen is per definitie aangebroken → het originele item krijgt `openedAt = vandaag` als het nog níét geopend was (bestaande datum blijft staan); het nieuwe stuk erfde die status (zelfde datum). → `200` + het **nieuwe** item. |
| GET | `/stock/inventory/expiring?days=7` | (lid) Spoedig verlopend (Home-dashboard): `expiresAt` ≤ vandaag+`days`, inclusief al verlopen (die gaan het hardst weg); default `days` = `stock.expiry-warning-days` (config, dev 7). |
| GET | `/stock/inventory/discard-stats` | (lid, v0.1.35) Cumulatieve tellers weggegooid & verlopen voor het Home-dashboard: `{week, month, year}`, elk `{expired, discarded}` (laatste 7/30/365 dagen). Bron: de discard-logs van `DELETE /stock/inventory/{id}` — `consume` telt níét mee. |
| POST | `/stock/inventory` (intern, door planning-service) | Restjes-aanmaak uit planning (zelfde contract, plus `source: {type: PREPARED_MEAL, mealId, recipeId}`). |
| DELETE | `/internal/households/{id}` (intern, door auth-service) | Cascade bij `DELETE /auth/households/{id}` (§3): al de voorraad + opslaglocaties van het huishouden. `X-User-Id`-header vereist; `204`. Níét via de gateway routeerbaar (de gateway kent alleen `/stock/**`). |

## 7. file-service (`/files`) — RustFS

- Upload: `multipart/form-data`, **JPG/PNG, max 8 MB**. Content-type ≠ beeld → `415`.
- Paden: `public/catalog/{naam}.{ext}` (globale catalogus, vrij leesbaar — v0.1.15:
  de 32 ge-seedde producttegels liggen op `public/catalog/{slug}.png`, exact de
  `photoRef` die §4 opslaat; een upload met scope `catalog` krijgt een UUID) en
  `{householdId}/recipes|products|avatars/{uuid}.{ext}` (tenant-gescopet).
- Tenant-check bij download: `X-Household-Id` moet met het pad matchen; mismatch → **404** (niet 403).
- De service slaat **geen** metadata in een eigen DB: de eigenaarsrefs wonen bij de domein-services.

| Methode | Path | Omschrijving |
|---|---|---|
| POST | `/files` | (lid) Multipart: `file` + `scope` (`recipes`\|`products`\|`avatars`\|`catalog`) + `recipeId?` (galerij). → `{ref: "files/{path}"}` |
| GET | `/files/{path...}` | (auth; tenant-check) Stroomt het bestand. Headers: `Content-Type`, `Cache-Control`. |
| DELETE | `/files/{path...}` | (lid; eigen tenant of `public`-eigenaar) Verwijderen. |

## 8. ai-service (`/ai`) — LLM-proxy (key per huishouden)

Sinds v0.1.21: de LLM-instelling (**base URL**, **API-key**, **model**) wordt
**per huishouden op de ai-service-backend** bewaard, zodat de AI voor het hele
huishouden werkt (ook voor leden die zelf geen key hebben).

Beveiliging:
- De API-key staat **nooit** in cleartext in de DB: AES-256-GCM-versleuteld
  (willekeurige IV per write) met de master-key `AI_ENCRYPTION_KEY`
  (64 hex-tekens, uit `.env`; dev-default mag in `application.yml`).
- De ruwe key wordt **nooit** naar een client geretourneerd (niet eens aan
  de OWNER: maximaal `keyPreview` = laatste 4 tekens) en **nooit** gelogd.
  Alleen als `Authorization: Bearer <key>` naar de provider verstuurd.
- Rollen (API.md §2.3, de backend beslist):
  - **OWNER** beheert: `PUT /ai/settings`, `DELETE /ai/settings`
    (als MEMBER → `403 FORBIDDEN`);
  - **elk lid** gebruikt: `GET /ai/settings`, `GET /ai/models`.
- Cascade: `DELETE /auth/households/{id}` → ai-service wist de rij (incl.
  de opgeslagen key) via `DELETE /internal/households/{id}` (API.md §3).

| Methode | Path | Omschrijving |
|---|---|---|
| GET | `/ai/settings` | (lid) `{configured, baseUrl?, model?, keyPreview?}`. `configured: false` + lege velden = nog niet ingesteld (OWNER: invullen; MEMBER: "de eigenaar beheert de AI-instellingen"). |
| PUT | `/ai/settings` | (OWNER) Body `{baseUrl, apiKey?, model?}` → retour dezelfde view. `baseUrl` verplicht, moet met `http://` of `https://` beginnen (anders `400 VALIDATION_ERROR`); `apiKey` verplicht bij het **eerste** opslaan, weggelaten bij latere wijziging = de bestaande key blijft; `model` leeg = wissen. |
| DELETE | `/ai/settings` | (OWNER) Instelling (incl. opgeslagen key) definitief wissen → `204`. |
| GET | `/ai/models` | (lid) Proxy → `{base}/models` met de **opgeslagen** key als Bearer-token. `[{id, owned_by?}]` voor de dropdown. Nog geen instelling → `400 LLM_CONFIG_MISSING`; fout provider-side → `502 LLM_UPSTREAM_ERROR` met Nederlands `message` (nooit met de key). |
| POST | `/ai/suggest-menu` | (lid) **AI-weekmenu (v0.1.33)** — `{from?}` (default eerstvolgende maandag; vóór v0.1.33 was dit `weekFrom`, niet meer geldig). Server-side: roept de **deterministische planning-motor** aan via `POST /internal/week-menu` op planning-service (tenant-headers doorgeven) → die levert per dag de **veilige, gescorede kandidatenlijsten** (strikt-gefilterd op allergenen + te-voorkomende producten van de **aanwezige** profielen die dag, met verjaardag-×2 en `birthdayAbsent`). De **LLM rangschikt alleen onder die veilige opties** en geeft per dag een `reason`; het JSON-schema beperkt elke dag tot één `main` (uit die dag's `main`-lijst) en, op een verjaardagsdag, één `dessert` (uit die dag's `dessert`-lijst). **Server-side validatie:** een dag buiten de veilige lijsten (hallucineerde/andere `recipeId`) valt terug op de **best beoordeelde** optie van die dag; `reason` blijft optioneel. Retour = **`WeekMenuProposal`** (zelfde vorm als `POST /planning/week-menu`, §5) met daarin per dag een optionele `reason` (max 200 tekens). `missingItems` bestaat niet meer (die komt met de boodschappenlijst, latere release). De app kan het voorstel in 1 tap `apply`-en via `POST /planning/week-menu/apply`. |
| POST | `/ai/suggest-menu/cancel` | (lid) **Server-side annulering (v0.1.33)** — zelfde patroon als `POST /ai/generate-recipe/cancel`: header `X-Request-Id` (verplicht) breekt de in-vlucht-provider-call af (géén credits meer na annulering). Tenant-check: de id hoort bij exact één huishouden; andermans/andere-huishouden → `404 NOT_FOUND`. |
| POST | `/ai/generate-recipe` | (lid) **AI-recept-voorstel (v0.1.26)** — `200` + `RecipeProposal`. Request `{description? (max 500 tekens), category? (recept-categorie-slug, §4), portions? (1–30)}`. Context wordt **server-side** verzameld uit de zusterservices (tenant alleen via gateway-headers, nooit uit de body): alle producten van het huishouden (globaal + eigen, via `GET /recipes/products?scope=global|household` — géén voorraadniveau), de namen van de eigen recepten (om overklap te vermijden), de product-categorie-masterlist (voor `newProducts[].category`), de allergen-masterlist, en de **allergenen + te-voorkomende producten van alle leden én kinderen** (auth-service; lege lijsten mogen). `newProducts[].storage` = voorgestelde opslagregels (conventie §4 Product). Ingrediënt met `productId: null` moet op naam overeenkomen met één `newProducts[]`-entry. Optionele header `X-Request-Id` (client-gegenereerd) = de correlatie-id voor `POST /ai/generate-recipe/cancel`; ontbreekt die, genereert de server een UUID. |
| POST | `/ai/generate-recipe/cancel` | (lid) **Server-side annulering (v0.1.27)** — `204`. Header `X-Request-Id` (verplicht) = de correlatie-id die de client bij `POST /ai/generate-recipe` meestuurde. Breekt de in-vlucht-provider-call af (de socket naar de provider sluit — de provider stopt, er verbranden **géén credits meer** nadat de gebruiker op "Annuleer" drukt). Tenant-check (AGENTS.md): de `X-Request-Id` hoort bij exact één huishouden; een `X-Household-Id` van een ander huishouden vindt de call niet. Id onbekend (reeds afgerond) óf andermans request → `404 NOT_FOUND`. |

`RecipeProposal` (voorstel — de service bewaart **nooit** zelf):

```
RecipeProposal {
  name, description?, category?,
  portions, prepMinutes, cookMinutes,
  ingredients: [{productId?, name, quantity, unit}],   // productId = catalogus-id of null (→ newProducts)
  steps: [string],
  newProducts: [{name, unit, units?: [{name, baseAmount, baseUnit}],
                 category (ProductCategory-id, §4), allergens?: [slug],
                 storage: {preferred (KAST|IJSKAST|DIEPVRIEZER|ANDER),
                           closed: {locatietype → "EXP"|ISO-8601}, open?: {…}}}]
}
```

App-flow: het voorstel tonen → pas na **expliciete goedkeuring** opslaan:
éérst de ontbrekende producten via `POST /recipes/products` (met de
voorgestelde velden), daarna het recept via `POST /recipes` — de
ingrediënten refereren dan het **nieuwe product-id** (geen `customName`).

Fouten bij `POST /ai/generate-recipe` (conform §1.1):

| HTTP | `code` | `message` (Nederlands, sans-key) |
|---|---|---|
| 200 | — | `RecipeProposal`-voorstel (niet bewaard) |
| 400 | `LLM_CONFIG_MISSING` | "Dit huishouden heeft nog geen AI-instelling — de eigenaar moet eerst de LLM-base URL en API-key invullen bij de instellingen." (ook: key niet meer leesbaar) |
| 400 | `VALIDATION_ERROR` | "De invoer is onvolledig of ongeldig." + `details` (bv. `portions` buiten 1–30, `description` > 500) |
| 502 | `CONTEXT_UNAVAILABLE` | "De {producten, allergenen, dieet-profiel}-service is niet bereikbaar / gaf een leeg of onherkenbaar antwoord — probeer het later opnieuw." |
| 502 | `LLM_UPSTREAM_ERROR` | "De LLM-provider gaf een fout (…)" / "is niet bereikbaar (…)" / "gaf een leeg of onherkenbaar antwoord — probeer het later opnieuw." (nooit de API-key) |
| 502 | `LLM_RESPONSE_INVALID` | "De AI gaf een onherkenbaar recept — probeer het nog een keer." (ook bij: geen receptnaam/stappen/ingredienten, te veel ingredienten, ingrediënt zonder eenheid, nieuw product zonder naam/basis-eenheid, of het voorstel **bevat een te-voorkomend allergeen** → veilig weigeren, géén automatische fix) |

## 9. mail-service (`/mail`) — dunne SMTP-relay (alleen intern)

Zin van bestaan: **één plek voor e-mail** (SMTP, MIME, afzender), zodat elke
service alleen de inhoud hoeft te componeren — geen eigen SMTP-config. De
relay kent géén domein- of gebruikerskennis en **blijft template-vrij**: de
callende service rendert zelf (auth-service doet dat v0.1.10 af uit
`templates/mail/*.text`/`.html` + `mail-templates.properties`) en stuurt de
afgemaakte inhoud — plus optionele bijlagen (v0.1.10) — door. **Alleen
bereikbaar op het interne netwerk**
(`kitchensync`) — **de gateway routeert `/mail` géén**, dus er is géén publiek
endpoint en géén tenancy/auth. **Synchrones verzenden**: de call retourneert
pas nadat de relay het bericht naar de SMTP-server (dev: Mailpit) heeft
afgegeven.

| Methode | Path | Body | Gedrag |
|---|---|---|---|
| POST | `/mail/send` | `{to, subject, text, html?, attachments?}` | Verstuur éér e-mail. `to` = geldig adres, `subject`/`text` verplicht, `text` = plain-text. `html` optioneel → dan `multipart/alternative` (plain + html, bijv. de reset-e-mail met QR). `attachments` (v0.1.10) = optionele lijst `{fileName, contentType?, contentId?, base64}`: met `contentId` → **inline**-bijlage (te refereren als `cid:{contentId}` in html, bijv. het mail-logo); anders gewone bijlage. Met bijlagen → `multipart/mixed` (lichaam als eerste part). `base64` moet geldige base64 zijn → anders `400`. Retour `200` (geen body). Foutformaat conform §1.1. |

| HTTP | `code` | `message` (Nederlands) |
|---|---|---|
| 200 | — | door de relay naar de SMTP-server afgegeven (geen body) |
| 400 | `VALIDATION_ERROR` | "De invoer is onvolledig of ongeldig." + `details` (veld → foutenlijst) |
| 502 | `SMTP_ERROR` | "Het e-mailbericht kon niet verzonden worden. Probeer het later opnieuw." |
| 500 | `INTERNAL` | "Er ging iets onverwachts mis. Probeer het later opnieuw." (géén stacktrace) |

> **Best-effort bij de caller:** een storing in de relay mag het oorspronkelijke
> request níet laten mislukken — auth-service vangt de fout, logt hem, en laat
> b.v. "wachtwoord vergeten" toch `202` retour gaan (de gebruiker kan immers
> "opnieuw aanvragen"). De caller beslist dus zelf wat een `502` betekent.

## 10. Gateway-gedrag

- Routes: `/auth/** → auth:8081`, `/recipes/** → recipe:8082`, `/planning/** → planning:8083`,
  `/stock/** → stock:8084`, `/files/** → file:8085`, `/ai/** → ai:8086`.
  **`/mail/**` wordt géén gerouteerd** (mail-service is alleen intern bereikbaar, §9).
- Unsecure routes (zonder token): `POST /auth/register`, `POST /auth/login`,
  `POST /auth/password-reset/request`,
  `POST /auth/password-reset/confirm`,
  `POST /auth/password-reset/verify-code` (v0.1.8 — code + e-mailadres zijn
  de check, de server munt de token),
  `GET /auth/password-reset/{token}/status`
  (v0.1.5 — de token zelf is de machtiging),
  `POST /auth/email-change/verify-code` (v0.1.13 — code + nieuw adres zijn
  de check, de server munt de token),
  `POST /auth/email-change/confirm` (v0.1.13),
  `GET /auth/email-change/{token}/status` (v0.1.13 — de token zelf is de
  machtiging). `POST /auth/me/email-change` blijft **auth'd** (de aanvraag
  is account-gebonden: userId = `X-User-Id` uit de sessie, nooit uit de
  body). Alles anders vereist een geldige sessie.
- **Rate limiting**: in-memory fixed window, default **120 req/min per user** (fallback per IP),
  header `X-RateLimit-Remaining`; `429 + Retry-After` bij overschrijding.
  (Bewuste keuze: geen Redis — één gateway-instance in deze deploy.)
- **SSE**: géén `httpclient.response-timeout` op de gateway — in SCG 5.x is een
  gezette waarde (ook `0s`) een harde deadline op de volledige response
  (`0s` = onmiddellijk `504`); afwezig = onbeperkt, zodat
  `/planning/shoppinglist/events` open mag blijven. Géén response-buffering op die route.
- **CORS** (alleen lokale browser-testing: Flutter-web, API-tooling):
  - toegelaten origins = `gateway.cors.allowed-origins`
    (default `http://localhost:3000, http://127.0.0.1:3000`; override `CORS_ALLOWED_ORIGINS`);
    onbekende origin → `403`.
  - methods `GET,POST,PUT,PATCH,DELETE,OPTIONS,HEAD`;
    headers incl. `Authorization`, `X-Refresh-Token`, `X-Request-Id`
    (generate/cancel-correlatie, §8 v0.1.27). Er zijn **géén `X-Llm-*-headers`**
    meer: de LLM-instelling komt uitsluitend uit de opgeslagen huishoudens-instelling (§8).
  - **exposed headers**: `X-Access-Token`, `X-Refresh-Token`, `Retry-After` —
    de roterende tokens moeten uit de response leesbaar zijn in de browser.
  - `allowCredentials=false` (auth is header-based, geen cookies);
    preflights worden beantwoord door de gateway, downstream services blijven onberoerd.
  - Native (mobile) clients sturen geen `Origin` en zijn niet afhankelijk van CORS.

## 11. SSE-events (boodschappenlijst)

`GET /planning/shoppinglist/events` · `Content-Type: text/event-stream`

**Operatief vanaf v0.1.34** (planning-service; de gateway-route en
`spring.sse.timeout` stonden daar al klaar). Elke boodschappenmutatie
(§5 Boodschappenlijst / missing-items) broadcast een event naar alle
openstaande streams van **dat huishouden**.

| `event` | `data` (JSON) |
|---|---|
| `item-added` | `{item}` — het volledige `ShoppingListItem` (§5-model) |
| `item-changed` | `{item}` — het bijgewerkte `ShoppingListItem` (o.a. `checked`, `checkedBy`) |
| `item-removed` | `{id, name}` |
| `list-cleared` | `{}` |
| `pong` | `{}` (keep-alive elke 25 s, zodat de stream openblijft en de gateway/intermediaries hem niet als inactief afsluiten) |

Client: bij `401` → sessie verlopen → login-scherm. Bij stream-herstel: eerst
`GET /planning/shoppinglist` om de volledige staat te syncen, daarna events verwerken.

## Changelog

- **0.1.35** (2026-12-19) — **Discard-log + weggegooid/verlopen-stats: stock-service.**
  - **§6 stock-service — model** `DiscardStats` (per huishouden;
    `{week, month, year}`, elk `{expired, discarded}`) + `DiscardStats.Period`.
  - **§6 stock-service — discard-log (v0.1.35):** `DELETE
    /stock/inventory/{id}` registreert nu een discard-logregel (naam,
    hoeveelheid, eenheid op het moment van verwijderen + reden). Automatische
    classificatie: vervaldatum vóór de dag van verwijderen → `expired`,
    anders `discarded`. `consume` (verbruiken) logt níét — dat is géén afval.
  - **§6 stock-service — nieuw endpoint** `GET
    /stock/inventory/discard-stats` (lid; read-only): de cumulatieve tellers
    over de laatste 7 / 30 / 365 dagen voor het Home-dashboard.
  - **§3 cascade:** `DELETE /auth/households/{id}` wist nu ook de
    discard-logs van het huishouden (`/stock/internal/households/{id}`).
  - Frontend: de Home-tab toont hiermee de "weggegooid & verlopen"-stats
    (week/maand/jaar) naast de bestaande dashboard-kaarten.

- **0.1.34** (2026-12-18) — **Boodschappenlijst + missing-items: planning-service.**
  - **§5 planning-service — model** `ShoppingListItem` (per huishouden;
    `name` + optionele `quantity`/`unit` (zelfde conventie als §6 v0.1.32),
    `checked` + `checkedBy`, `addedBy`, `createdAt`/`updatedAt`).
  - **§5 planning-service — Boodschappenlijst** (één gezamenlijke lijst per
    huishouden, elk lid mag schrijven, géén OWNER-grenzen):
    `GET /planning/shoppinglist` (volledige staat = re-sync-bron),
    `POST /planning/shoppinglist` (`201`),
    `PATCH /planning/shoppinglist/{id}` (o.a. `checked` → vult `checkedBy`;
    ontvinken wist `checkedBy`), `DELETE /planning/shoppinglist/{id}`,
    `DELETE /planning/shoppinglist` (alles wissen). **Duplikaat-rijen
    toegestaan**; server-retour = `createdAt`-volgorde.
  - **§5 planning-service — missing-items** (v0.1.34, oorspronkelijk
    gecontracteerd als "to-shopping"): `GET /planning/missing-items?from=`
    (tekorten over het 7-daags venster, voorraad-aftrek met unit-match,
    `customName`-ingredienten meegenomen met ruwe hoeveelheid,
    `avoidedBy`-merking op te-voorkomende producten) +
    `POST /planning/shoppinglist/from-missing` (zelfde berekening, toevoegt
    aan de lijst, slaat al-ongevinkte items over → `{added, skipped}`).
  - **§11 SSE** wordt **operationeel**: `GET /planning/shoppinglist/events`
    levert nu de events (`item-added`, `item-changed`, `item-removed`,
    `list-cleared`, `pong` elke 25 s) van alle boodschappenmutaties.
    Gateway-route + `spring.sse.timeout: 0` stonden daar al klaar (v0.1.33).
  - **§5 Internal:** `DELETE /internal/households/{id}` cascade uitgebreid
    met de boodschappenlijst.
  - **Foutcodes:** `400 VALIDATION_ERROR` (naam/quantity/eenheid),
    `404 RESOURCE_NOT_FOUND` (item buiten het huishouden),
    `502 CONTEXT_UNAVAILABLE` (stock/recipe onbereikbaar bij missing-items).

- **0.1.33** (2026-12-17) — **Weekmenu: planning-service operationeel (week, maaltijden, aanwezigheid, suggestions, weekmenu + apply) + AI-weekmenu met verjaardag-bonus.**
  - **§3 auth-service:** `GET /auth/households/{id}/members` bevat voortaan `birthDate?`
    per lid (zelfde bron als `User.birthDate`; kindprofielen hadden hem al).
  - **§5 planning-service wordt operationeel** (vóór: leeg scaffold, al het §5-oppervlak
    leverde `404`): modellen `Meal` (`type: MAIN|DESSERT`, uniek per
    huishouden + dag + type) en `DayPresence` (alleen **afwezige** profielen
    bewaard; géén rij = iedereen aanwezig). Endpoints:
    `GET /planning/week?from=`, `POST/PATCH/DELETE /planning/meals`,
    `GET /planning/suggestions?date=&type=MAIN|DESSERT` (de veilige picker),
    `GET /planning/presence` + `PATCH /planning/presence/{date}`
    (volledige vervanging, onbekend profiel → `404`),
    `POST /planning/week-menu` (deterministische generator) en
    `POST /planning/week-menu/apply` (atome vervanging van het 7-daags
    venster; één `404` = niets gewijzigd).
  - **Generatorregels (weekmenu):** veiligheid-vóór-keur —
    **strikte filter per dag op de aanwezige profielen** (allergenen én
    `avoidProducts` van álle aanwezigen, leden én kinderen); ingrediënt met
    `customName` zonder `productId` → recept blijft toegelaten, dag krijgt
    een `warnings`-entry. **Scoring** = gewogen gemiddelde van de
    recept-ratings (API.md §4) van de aanwezige profielen die dag (profiel
    zonder rating telt níét mee); de **jarige** van de dag weegt
    **×2** (config `planning.birthday-weight`, default `2`). **Variëteit:**
    reeds in de week gepland recept wordt beboet
    (`planning.variety-penalty`, default `3`). **Dessert** alleen op een
    verjaardagsdag (categorie `desserts-gebak`, zelf strikt-gefilterd);
    `birthdayAbsent` = `true` als de jarige die dag afwezig staat → de app
    vraagt "alsnog een dessert?". Geen veilig recept op een dag →
    `main: null` + `warnings`.
  - **§8 ai-service:** `POST /ai/suggest-menu` geïmplementeerd: roept
    `POST /internal/week-menu` (planning-service, deterministische motor)
    aan → per dag de **veilige, gescorede kandidatenlijsten**; de LLM
    rangschikt **alleen** onder die opties + `reason` per dag (max 200
    tekens). Server-side validatie: hallucineerde/onveilige `recipeId` →
    fallback op de best beoordeelde veilige optie van die dag. Retour =
    `WeekMenuProposal` (zelfde vorm als planning + `reason`);
    `missingItems` verdwenen (komt met de boodschappenlijst). Nieuw
    `POST /ai/suggest-menu/cancel` (zelfde `X-Request-Id`-patroon als
    generate-recipe; géén credits meer na annulering). Request was vóór
    `{weekFrom}` — nu `{from?}` (default eerstvolgende maandag).
  - **§3 cascade:** `DELETE /auth/households/{id}` roept voortaan ook
    `DELETE /internal/households/{id}` op planning-service (maaltijden +
    aanwezigheid) aan. `/internal/**` op planning-service is níét via de
    gateway routeerbaar (zelfde conventie als stock-service).
  - **Frontend:** de Planning-tab (stub) wordt de echte weekmenu-pagina:
    weekview (7 dagen, 🎂-badge), profiel-chips per dag (afwezig/aanwezig),
    voorstelscherm (picker per dag, dessert-vraag bij afwezige jarige,
    exclusie-hint, deterministisch óf AI), `apply` en beheren van de
    bewaarde week (wijzigen/wissen per dag).
  - Buiten scope (blijven gecontracteerd, latere releases): kookstatussen,
    meal-ratings, missing-items/`to-shopping`, boodschappenlijst + SSE
    (§11), roosters, restjes-flow.
- **0.1.32** (2026-12-17) — **Structuurde hoeveelheden: getal + statische eenheid per item, server trekt af (§6).**
  - `InventoryItem`: `customUnit` + `quantityText` (vrije tekst) → `unit`
    (statische eenheid per item: "gram", "stuk", "liter", …) + `quantity`
    (getal > 0 in die eenheid). Dev-data gewist en opnieuw toegevoegd
    (geen migratie).
  - `POST /stock/inventory`: `{…, quantity, unit, …}` — beide verplicht
    (`400`); `customUnit` verdwenen.
  - `PATCH /stock/inventory/{id}`: `quantity?` = de **nieuwe totale**
    hoeveelheid (getal > 0; ≤ 0 → `400`; afwezig = ongewijzigd). De
    geopend-regel (v0.1.30) hecht nu op een locatie-wissel **en**
    `quantity`.
  - `POST …/consume`: `{usedQuantity?, usedUnit?}` = **wat je gebruikt
    hebt** — de **server trekt af** (`rest = quantity − usedQuantity`):
    rest ≤ 0 → item verdwijnt (`204`); meer gebruikt dan er was → `400`.
    `usedUnit` optioneel: indien aanwezig moet hij op de `unit` van het
    item slaan (case-insensitief), anders `400`.
  - `POST …/split`: `{splitQuantity, splitUnit?, locationId?,
    confirmRefreeze?}` — de client stuurt alleen het **nieuwe** stuk; de
    **server trekt af** (het origineel houdt `quantity − splitQuantity`;
    rest ≤ 0 → `400`, een volledige verplaatsing hoort bij `PATCH`).
    `splitUnit` optioneel, zelfde matching-regel.
  - `GET /stock/inventory?search=`: matcht op `customName`, `unit` of het
    getal van `quantity` (case-insensitief).
  - §5 `POST /planning/leftovers` (richting): `{name, quantity, unit, …}`.
  - Frontend: toevoegens-sheet (aantal + eenheid; product modus vult
    aantal=`1` + basis-eenheid in), consume/split-sheet ("wat je gebruikt
    hebt" resp. "nieuw stuk" — de server rekent bij), model/service,
    quick-actie en tests.
  - Tests: stock-service 67/67; frontend 255/255 (+ analyze clean).
- **0.1.31** (2026-12-17) — **8×8 categorieën + nieuwe seeds, recept-fork weg, en ratings per huishoudenslid (incl. kindprofielen).**
  - **Productcategorieën 10 → 8** (vaste slugs, `ProductCatalog.CATEGORIES`):
    `groenten-fruit | vlees-vis-vervangers | zuivel-kaas-eieren |
    brood-granen-droogwaren | conserven-sauzen-kruiden | diepvries |
    snacks-zoet | dranken` — ids blijven deterministische UUIDv3 op de slug
    (geen migratie nodig; de dev-DB wordt gewist).
  - **Productcatalogus 32 → 40 globale producten:** de 32 bestaande zijn
    over de 8 nieuwe categorieën herverdeeld (bv. `ham` →
    `zuivel-kaas-eieren`, `rijst` → `brood-granen-droogwaren`) en er
    komen 8 nieuwe bij: `appelsap`, `chips`, `diepvriesgroenten`,
    `frieten`, `ijs`, `koekjes`, `koffie`, `thee` (diepvries/snacks-zoet/
    dranken — de 3 categorieën die vóórheen géén eigen producten hadden).
    `GET /recipes/products` en `GET /recipes/product-categories`
    ongewijzigd in vorm.
  - **Receptcategorieën 5 → 8** (slugs, §4 note):
    `ontbijt-brunch | lunch-broodjes | voorgerechten-hapjes | soepen-salades |
    hoofdgerechten | bijgerechten-sauzen | desserts-gebak | dranken-smoothies`.
  - **Globale receptencatalogus 4 → 10** (+6, één per nieuw lege categorie:
    `garnituurtje`, `ham-kaas-broodjes`, `bruschetta-met-tomaten`,
    `tomatensouep-met-room`, `geroosterde-groenten`,
    `banaan-yoghurt-smoothie`) — elk met een eigen foto op
    `files/public/recipes/{slug}.png`. De file-service-seed is
    **real-image-preferred met deterministische tegel-fallback**: een
    ontbrekende/ongelezen PNG levert een 512×512-gegencodeerde tegel in
    plaats van een gebroken seed (getest; `RecipePhotoSeedTest`).
  - **Fork van globale recepten opgeheven:** `POST /recipes/{id}/fork`
    verdwenen, `Recipe.originRecipeId` uit het model, "Kopieer"-knoppen en
    `originRecipeId`-velden in de app weg. Globale recepten blijven
    **alleen-lezen én beoordeelbaar** (de catalogus is nu de plek waar
    ratings het meest zin hebben: gezamenlijke voorkeur over de hele
    catalogus).
  - **Nieuw in §4: `RecipeRating` + `RateRecipeRequest`** — één rating per
    **huishouden + recept + profiel** (upsert, nooit een dubbel record).
    Profiel = de aanroeper zelf (`forProfileId` weggelaten) óf een
    **kindprofiel** (ouders raten vóór de kinderen — die hebben geen
    account). "Namens kind" gevalideerd via auth-service
    `GET /auth/households/{id}/children` (nieuw `HouseholdClient`,
    zelfde conventie als ai-service `ContextClient`): onbereikbaar/onleesbaar
    → `502 CONTEXT_UNAVAILABLE` (§1.1, nieuw in de tabel); onbekend kind →
    `404` (anti-lek). Endpoints: `POST /recipes/{id}/ratings`,
    `GET /recipes/{id}/ratings`, `GET /recipes/{id}/ratings/average`,
    `DELETE /recipes/{id}/ratings?profileId=`.
  - **§5 `MealRating` uitgebreid:** `userId` → `profileId (userId|childId)` +
    `ratedByUserId` (zelfde conventie als `RecipeRating`) en
    `POST /planning/meals/{id}/rating` accepteert `forProfileId?`.
    (Planning-service zelf blijft scaffold — dit is de contractrichting
    zodra de ratings-consumptie er komt.)
  - **Frontend (geen contractveranderingen behalve bovenstaand):**
    - **Categorie-filter = dropdown** ("Alle" + de 8) op de Producten- én
      Recepten-tab, **niet** chips; "Persoonlijk" is een **aparte**
      `FilterChip` naast de dropdown die de globale catalogus uitsluit
      (producten: `GET /recipes/products?scope=household` — bestaande
      v0.1.16-param; recepten: de `GET /recipes/catalog`-call wordt
      lokaal overgeslagen).
    - **Beoordelingen- sectie** in het receptdetail (eigen én globaal):
      gemiddelde + aantal, bestaande ratings per profiel met
      opmerking + verwijderen (bevestiging), 1–5 sterren + optionele
      opmerking, "Beoordeel voor…"-picker (jezelf + kindprofielen,
      best-effort: een mislukte children-call breekt het detail niet).
    - `DropdownButtonFormField.value` → `initialValue` (deprecation,
      Flutter ≥ 3.33).
  - **Tests:** recipe-service 82/82 (rating-service unit + integration;
    fork-tests verwijderd; seed/tests aangepast op 8/8 + 40 + 10),
    file-service 51/51 (seed-counts + tegel-fallback), frontend 255/255
    + `flutter analyze` clean (incl. 5 nieuwe rating-section-tests).
  - `AI_use.md`: Feature 59-entry (zie daar).

- **0.1.30** (2026-12-17) — **"Geopend" bij deels verplaatsen / splitsen (v0.1.29-vervolg).**
  - **Rule (stock-service):** een **deels verplaatsing** (locatie-wissel
    **en** `quantityText`) betekent aangebroken → het item krijgt
    `openedAt = vandaag` **als het nog niet geopend was** (een bestaande
    `openedAt` blijft staan — de eerste opening wordt behouden). Een
    **volledige** verplaatsing (zonder `quantityText`) raakt `openedAt`
    níét aan: het is nog netjes verpakt. `consume` raakt `openedAt` níét
    aan (gebruiken = weg, niet "geopend").
  - **Splitsen is per definitie aangebroken:** `POST /stock/inventory/{id}/split`
    zet `openedAt = vandaag` op het **originele** item (als nog niet
    geopend); het **nieuwe** stuk erft die status (zelfde datum) — het
    nieuwe stuk is immers ook al gebruikt/aangebroken.
  - Frontend (geen contractverandering): **snelle acties op de
    voorraadkaart** (Gebruik / Verplaats / Splits, inline in de card,
    niet alleen in de item-sheet), `refreeze_guard.dart` deelt de
    `confirmRefreeze`-hersteld-na-409-flow tussen verplaatsen en
    splitsen.
  - **Tests:** stock-service 64/64 (unit + integration voor de
    geopend-regels op `PATCH` en `split`).
  - `AI_use.md`: Feature 58-entry (zie daar).

- **0.1.29** (2026-12-16) — **Voedselveiligheid in de voorraad: ontdooide/thaw-status, refreeze-regel, splitsen, geopend, en restjes-default-verval.**
  - **Model `InventoryItem` uitbreiding:** `thawed` (bool, default `false`),
    `openedAt?` (LocalDate, "geopend-sinds"), `placedAt` (Instant, sinds
    wanneer in de huidige locatie/Inname — automatisch bijgewerkt bij elke
    locatie-wissel; basis voor de "hoe lang in opslag"-weergave en de
    2-uur-hint voor bederfelijke items in de Inname).
  - **Thaw-regel:** verplaatsen **uit** een `DIEPVRIEZER`-locatie
    (`PATCH locationId`/`staged: true`, of `split`) zet automatisch
    `thawed = true`; `consume` raakt de status níét aan (750 g over uit
    1 kg bevrozen = nog bevrozen). `thawed: false` in `PATCH` =
    user-override.
  - **Refreeze-regel:** verplaatsen **naar** een `DIEPVRIEZER`-locatie met
    `thawed = true` → **`409 REFREEZE_CONFIRMATION_REQUIRED`** (nieuwe code,
    §1.1); met `confirmRefreeze: true` toegestaan. Geldt voor `PATCH` én
    `split`.
  - **Nieuw `POST /stock/inventory/{id}/split`:** `{originalQuantityText,
    splitQuantityText, locationId?, confirmRefreeze?}` — "250 g wegnemen én
    bewaren"; het nieuwe item erfde naam/product/expiry/`openedAt`/`source`;
    terugkeer van het **nieuwe** item.
  - **Restjes-default:** `POST /stock/inventory` met
    `source.type = PREPARED_MEAL` en geen `expiresAt` → verval per
    locatietype (koelkast/Inname +3d, vriezer +90d, kast/ander +2d;
    config `stock.leftovers-default-days.*`); geldt ook voor
    `POST /planning/leftovers` (§5); expliciete datum wint altijd.
  - `POST /stock/inventory` accepteert optioneel `thawed?`, `openedAt?`.
  - Frontend (geén contractverandering): Inventaris-tab vervangt de stub —
    groepspagina (Inname bovenaan) + filter-chips + search; toevoegen-sheet
    (product/eigen item/**restje**) met voorvul uit `Product.storage`
    (voorkeurslocatie + gesloten-houdbaarheid) en 3-niveau-locatiehints
    (aangebevolen ✓ / toegestaan / niet-aangeraden ⓘ — client-side,
    stock-service blijft product-agnostisch); item-sheet met Gebruiken /
    Splitsen / Geopend / ontdooide-toggle; refreeze-flow via
    `REFREEZE_CONFIRMATION_REQUIRED` → bevestigingsdialoog → retry met
    `confirmRefreeze`; badges bevrozen/ontdooide/geopend-sinds/"X uur in de
    Inname"; Home-kaart "Spoedig verlopend" (top 3 + teller → Inventaris
    "Verlopend"); stub-tekst "Kortingslijst" verdwijnt.

- **0.1.28** (2026-12-16) — **Peper & zout in de productcatalogus + naam-/categorie-zoeken op de Producten- en Recepten-tab.**
  - **Seed: +2 globale producten (30 → 32):** `peper` en `zout`
    (categorie `pantry`, eenheid `gram`, géén allergenen; `zout` met
    eenheid-variant `theelepel` = 6 gram; bewaarregels closed
    `{KAST: P36M}`, géén open-toestand) — zelfde conventie als
    `suiker`/`olijfolie` (§4). De file-service-tegels blijven 1:1
    (ook 32).
  - **`GET /recipes` en `GET /recipes/catalog`: nieuw `?category=`**
    = recept-categorie-slug (§4 note, v0.1.26); ongeldige slug →
    `400 VALIDATION_ERROR` (`details.category`) — consequent met de
    schrijfvalidatie. (De product-`?search=`/`?category=`-params zijn
    ongewijzigd; `category` blijft de ProductCategory-**id**.)
  - Frontend (geén contractverandering): zoekveld (debounced
    350 ms) + categorie-chips op de Producten-tab (masterlist-id) en
    de Recepten-tab (categorie-slug); de filters gelden voor beide
    segmenten — de tabwissel herlaadt met de actieve filters;
    filter-bewuste leeg-states; de TTL-cachekeys zijn uitgebreid met
    de nieuwe params.

- **0.1.27** (2026-12-16) — **Server-side annulering van de AI-recept-LLM-call: `POST /ai/generate-recipe/cancel`.**
  - **Nieuw endpoint `POST /ai/generate-recipe/cancel`** (§8, elk lid, `204`):
    breekt de in-vlucht-provider-call af zodra de gebruiker "Annuleer"
    drukt — de socket naar de provider sluit, de provider stopt en er
    **verbranden geen credits meer** nadat de app de wachttijd opgeeft.
    Header `X-Request-Id` (verplicht) = de correlatie-id die de client bij
    de generate-call meestuurde.
  - **`POST /ai/generate-recipe` accepteert optioneel `X-Request-Id`**:
    de client kiest de id (zodat ze bij cancel dezelfde kan meesturen);
    ontbreekt die, genereert de server een UUID.
  - LLM-client omgeschreven van blocking `RestClient` naar JDK
    `HttpClient.sendAsync`: de in-vlucht-call is nu **cancellable** —
    `CompletableFuture.cancel(true)` sluit de provider-socket (empirisch
    geverifieerd: de provider ziet EOF binnen ~1s). Time-out (`ai.request-timeout`)
    blijft `502 LLM_UPSTREAM_ERROR`; annulering gooit **géén** fout (de
    call is al genegeerd).
  - Generate-call rendert via `DeferredResult` (geen blokkerende
    request-thread bij een tot-2-min LLM-call); de completion-handler
    ontwrapt `CompletionException`/`ExecutionException` zodat de
    `ApiException` (bv. 502) door de handler op het juiste type gematcht
    wordt — niet de generieke 500.
  - Tenant-check (AGENTS.md): cancel uit een **ander** huishouden vindt de
    call niet; onbekend id (reeds afgerond) óf andermans request → `404 NOT_FOUND`.
  - Frontend: "Annuleer" stuurt nu — naast de lokale race die de UI direct
    losmaakt — een best-effort `POST /ai/generate-recipe/cancel` (zelfde
    `X-Request-Id`), dus de server stopt de call daadwerkelijk.

- **0.1.26** (2026-12-15) — **AI-receptgeneratie: `POST /ai/generate-recipe` + recept-categorie + `avoidProducts` in het lid-profiel.**
  - **Nieuw endpoint `POST /ai/generate-recipe`** (§8, elk lid): genereert
    één recept-**voorstel** (`RecipeProposal`, `201`) — de service bewaart
    niets; de app toont het voorstel en slaat het pas op na **expliciete
    goedkeuring** (éérst ontbrekende producten via `POST /recipes/products`,
    daarna `POST /recipes` met de nieuwe product-ids).
    - Context server-side (tenant uitsluitend uit gateway-headers):
      **alle producten** van het huishouden (globaal + eigen, géén
      voorraadniveau), de namen van de eigen recepten (om overklap te
      vermijden), de product-categorie- en allergen-masterlist, en de
      **allergenen + te-voorkomende producten van alle leden én kinderen**
      (via auth-service; lege lijsten mogen).
    - `newProducts[]` dragen alle verplichte velden voor
      `POST /recipes/products` (naam, productcategorie-id, basis-eenheid) +
      een **opslagsvoorstel** (`storage`) + optionele eenheidsopties
      (`units[]`) + allergenen.
    - Ingrediënt met `productId: null` moet op naam matchen met
      `newProducts[]`; het voorstel **bevat een te-voorkomend allergeen**
      → `502 LLM_RESPONSE_INVALID` (veilig weigeren, géén auto-fix).
    - Foutcodes: `400 LLM_CONFIG_MISSING`, `400 VALIDATION_ERROR`,
      `502 CONTEXT_UNAVAILABLE`, `502 LLM_UPSTREAM_ERROR`,
      `502 LLM_RESPONSE_INVALID` (Nederlandse meldingen, nooit de API-key).
  - **Recept-categorie** (§4): nieuw optioneel veld `Recipe.category` met
    de vaste slugs `hoofdmaaltijd | snack | dessert | drank | andere`
    (leesbaar, géén UUID — zelfde rationale als de allergen-slugs).
    `POST /recipes` accepteert `category?`; `PATCH /recipes/{id}` tri-state
    (`""` = wissen); onbekende slug → `400 VALIDATION_ERROR`. De 4
    ge-seedde globale recepten hebben voortaan een categorie; fork
    draagt de categorie over. De app toont de categorie als badge op de
    recept-kaarten en kan filteren.
  - **auth-service:** `MemberDto` bevat voortaan `avoidProducts`
    (was afwezig; `User.avoidProducts` bestond al) — nodig zodat
    ai-service de te-voorkomende producten van **elk lid** kan opvragen
    (kindprofielen hadden het veld al). `GET /auth/households/{id}/members`
    retourneert dus nu `{allergens[], avoidProducts[]}` per lid.
  - **Tests:** ai-service 56/56 (unit + integration: valse LLM-provider,
    allergenen-weigering, context-storing, config-missing), recipe-service
    64/64 (categorie-validatie), auth-service 88/88 (`avoidProducts` in het
    lid-profiel), frontend 196/196 (voorstel-flow: goedkeuren = product vóór
    recept met nieuw product-id; verwerpen = géén schrijfcalls; fouten
    inline).

- **0.1.25** (2026-12-15) — **Frontend-bugfix: productnamen in plaats van UUID's bij recepten — geén API-veranderingen.**
  - **Oorzaak 1:** een eenmalige mislukte per-id product-ophaling
    (bv. 429 rate-limiet) werd **permanent** als gefaald gemarkeerd →
    de resterende sessie toonde de ruwe product-UUID in
    ingrediënten-chips/detail. Nu: **tijdgebonden** herpoging (60 s),
    daarna automatisch opnieuw.
  - **Oorzaak 2:** met de cache "uit" (TTL = 0) leverden de bulk
    naam/allergen-lookups systematisch een leeg map (de retour kwam
    alleen uit de caches). Nu: de lookups lezen rechtstreeks uit de
    ophaling; de caches zijn puur versnelling.
  - **Verminderd request-volume:** parallelle naam- én
    allergen-lookups delen nu per product-id **één**
    `GET /recipes/products/{id}` en **één** brede globale ophaling
    (was: tot 2 requests per id).
  - **Tests:** frontend 189/189 — `flutter analyze` + `flutter test`
    groen (3 nieuwe regressie-tests in `data_cache_test.dart`).

- **0.1.24** (2026-12-15) — **Frontend: recept-ervaring (edit-knop + allergenen uit de ingrediënten) — geén API-veranderingen.**
  - **Recepten "Mijn recepten":** tikken op een kaart opent nu het
    (read-only) detail-scherm — bewerken ging via de kaart zelf; nu staat
    er een **"Bewerk"-knop** op de kaart én onderin het detail-scherm
    ("Bewerk recept") die het bewerkingsformulier opent. Globale
    catalogus-recepten ongewijzigd (tikken = detail, "Kopieer" = forken).
  - **Allergenen in het recept-detail:** de "Allergenen"-sectie toont de
    **unie over de ingrediënten** van het recept — afgeleid uit de
    productcatalogus (§4 `allergens`-velden), met de EU-14-namen uit
    `GET /recipes/allergens`. Alleen frontend: geen nieuwe endpoints,
    geen andere request-bodies (alle bestaande calls, allemaal gecacht).
  - **Tests:** frontend 186/186 — `flutter analyze` + `flutter test` groen.

- **0.1.23** (2026-12-15) — **Globale recept-catalogus: 4 ge-seedde recepten met foto's (§4), plus frontend-verbeteringen (geén API-veranderingen).**
  - **§4 seed:** recipe-service start met 4 **globale** recepten (`householdId == null`,
    alleen-lezen, forkbaar via `POST /recipes/{id}/fork`) die uitsluitend
    catalogus-producten uit §4 gebruiken: *Kipstoofpot*, *Pasta met tomaten en kaas*,
    *Gebakten zalm met groenten*, *Appeltaart met amandelen*. Idempotent
    (deterministische UUID v3 per slug — zelfde conventie als de productcatalogus),
    bestaande recepten blijven ongewijzigd.
  - **§7 foto's:** bij elke seed-recept hoort een getekende foto op
    `public/recipes/{slug}.png` (file-service, `RecipePhotoSeed`); de seed leest ze
    uit de classpath en valt terug op de gegenereerde tegel als die afwezig is.
    Afgeschakeld met `kitchensync.recipe.photos.seed=false` (test-default).
  - **Frontend (geén contractverandering):**
    - Producten-tab: nieuw "Catalogus"-segment — globale producten
      alleen-lezen (géén wijzigen/verwijderen, géén FAB), naast "Mijn producten".
    - Ingrediënt-picker bij recepten: live-zoek met 350 ms-debounce (server-side),
      toont **globale én eigen** producten samen (geén `scope`-restrictie meer) en
      een product-foto-tile per rij (fallback-icoon bij afwezigheid/fout).
    - **Ingrediënt-namen (bugfix):** zowel het wijzigingsformulier als het
      catalogus-scherm toonden de product-**UUID** in plaats van de naam —
      nu lost de app de `productId`'s best-effort op tot een naam (zelfde
      `namesFor`-lookup als de product-chips); onoplosbare ids blijven de id.
    - **Read-only recept-detail:** tikken op een catalogus-kaart opent een
      detail-scherm (hoofd-foto, beschrijving, meta-regel, ingrediënten met
      naam + hoeveelheid + eenheid, bereidingsstappen). Globale recepten
      blijven niet te wijzigen — de enige actie is forken ("Kopieer").
    - **Data-cache (TTL):** product- en receptlijsten én productnaam-lookups
      worden lokaal (in-memory, per sessie) gecacht — standaard **3 min**,
      instelbaar onder *Instellingen → Algemeen → Gegevens-cache (TTL)*
      (uit / 30 s / 1 / 3 / 5 / 10 min) — om de rate-limited gateway te
      ontlasten. Caches worden leeggemaakt na een **eigen**
      wijziging/verwijdering van dat product/recept (direct, niet pas na
      TTL-expiry), bij logout/account-verwijdering/sessie-verloren en bij
      huishoudenswissel (géén data-overloop tussen huishoudens);
      "uit" = alles altijd live.
  - **Tests:** recipe-service 61/61, file-service 51/51, frontend 183/183 —
    `mvn verify` en `flutter analyze` + `flutter test` groen.
- **0.1.22** (2026-12-14) — **Kindprofielen krijgen `avoidProducts` (§3), zelfde conventie als `User.avoidProducts` (v0.1.16).**
  Een kindprofiel had alleen allergenen; nu heeft het ook
  **te-vermijden-producten** — product-ids uit de globale productcatalogus
  (recipe-service, §4) die de app overal uit de weg moet houden
  (recept-suggesties, boodschappenlijst).
  - **Contract (§3 Kindprofielen):** `ChildDto` krijgt
    `avoidProducts: [productId…]` (altijd een lijst, ook leeg); `POST`
    body accepteert `avoidProducts[]` (optioneel, default `[]`); `PATCH`
    tri-state: `null` = ongewijzigd, `[]` = wissen (zelfde conventie als
    `allergens` en als `User.avoidProducts`). **Géén** server-side
    validatie op bestaan van de ids — consistent met
    `User.avoidProducts` (de ids worden ondoorzichtig opgeslagen;
    onbekende ids tonen de app zelf terug).
  - **Backend (auth-service):** `ChildProfile` krijgt een
    `avoidProducts` element-collection (tabel `child_avoid_products`,
    zelfde pattern als `child_allergens`/`user_avoid_products`);
    `CreateChildRequest`/`PatchChildRequest`/`ChildDto` +
    `ChildProfileService`/`HouseholdService` mapping.
  - **Frontend (Flutter):** `ChildProfile` model + `HouseholdService`
    parsen/versturen `avoidProducts`; het kind-formulier
    (`ChildProfileFormSheet`, bottom sheet) heeft naast naam +
    geboortedatum + allergenen nu ook een "Te vermijden producten"
    sectie (zelfde product-picker als het volwassen profiel); kaart +
    lijst tonen beide chip-sets.

- **0.1.21** (2026-12-14) — **AI-instellingen per huishouden op de backend (§8, ai-service) + owner-transfer ververst de sessie (frontend).**
  De LLM-instelling (base URL, API-key, model) hoort thans bij het
  **huishouden**, zodat de AI voor alle leden werkt. De key wordt
  AES-256-GCM-versleuteld op de ai-service (master-key `AI_ENCRYPTION_KEY`
  uit `.env`) en nooit naar een client teruggegeven (maximaal `keyPreview`
  = laatste 4 tekens) noch gelogd. Vóór v0.1.21 reisde de key per request
  mee (`X-Llm-*`-headers, "BYO per apparaat") en had de service géén DB.
  - **Contract (§8):** `GET/PUT/DELETE /ai/settings` (OWNER beheert; elk
    lid leest) + `GET /ai/models` (proxy met de opgeslagen key als
    Bearer-token). Rollen: `PUT/DELETE` als MEMBER → `403 FORBIDDEN`;
    onbekende/ontbrekende tenant-header → `401 UNAUTHENTICATED`;
    niet-geconfigureerd → `400 LLM_CONFIG_MISSING` (models) respectievelijk
    `configured: false` (settings view); provider-fout → `502
    LLM_UPSTREAM_ERROR` (Nederlands, sans-key).
  - **Backend (ai-service):** nieuwe module `be.kitchensync.ai` met
    `AiSettings`-entity (Postgres, eigen `postgres-ai`-container),
    `AiKeyCipher` (AES-256-GCM, willekeurige IV per write), `LlmClient`
    (RestClient → `{base}/models`), `AiSettingsService` (rolregels +
    validatie) en `AiSettingsController` + `InternalHouseholdsController`
    (cascade: `DELETE /internal/households/{id}`, API.md §3).
    Foutformaat conform §1.1 via `ApiExceptionHandler`.
  - **Cascade (auth-service):** `CASCADE_BASE_URLS` krijgt
    `http://ai-service:8086` (infra compose), zodat
    `DELETE /auth/households/{id}` de AI-instelling (incl. opgeslagen key)
    mee wisst.
  - **Frontend (Flutter):** na `POST …/transfer-owner` (204) roept
    `MembersPage` nu `auth.switchHousehold(huishoudenId)` aan — de
    backend herleest de rol uit de DB en munt een nieuwe token-pair met de
    rol **MEMBER**, zodat de instellingenpagina niet langer "Verwijder
    huishouden" toont aan de voormalige eigenaar (zelfde patroon als
    zelf-removal). Nieuw: AI-instellingenpagina onder het actieve
    huishouden in de instellingen (URL + API-key + model-dropdown via
    `GET /ai/models`); members zien "AI ingesteld ✓" en kunnen de AI
    gebruiken, de key is voor hen niet zichtbaar.
  - **Tests:** ai-service +unit (crypto, service-rolregels, LLM-proxy met
    fake-provider) +integratie (Testcontainers Postgres, 12 scenarios
    incl. Bearer-header-check, key-lek-checks, cascade). Frontend:
    transfer-owner-widgettest (sessie ververst → MEMBER). `mvn verify`
    groen; `flutter analyze` + `flutter test` groen.

- **0.1.20** (2026-12-14) — **Account verwijderen vanaf de profielpagina: `DELETE /auth/account` (§3).**
  Een gebruiker kan nu zijn eigen account definitief verwijderen (met
  bevestiging in de app); de regels rond eigenaarschap beëindigen de
  deelnames en wissen alleen wat mag.
  - **Backend (auth-service):** `DELETE /auth/account` (auth, tenant-context
    uitsluitend uit de gateway-header `X-User-Id`) → `204`.
    `AccountDeletionService` checkt **vóórdat er iets wordt gewist** (een
    `409` laat geen spoor na): `OWNER` van een huishouden met nog andere
    leden → `409 CONFLICT` met `details.households` (de namen) — eerst het
    eigenaarschap overdragen (`POST /auth/households/{id}/transfer-owner`).
    Anders, in deze volgorde: (1) **alle** refresh-sessies van de user
    intrekken — `REQUIRES_NEW`, en **vóórdat** de omvattende transactie zelf
    rijen in `refresh_sessions` lockt (anders self-deadlock); (2) huishoudens
    waarvan de user het enige lid is cascade-verwijderen (zelfde cascade als
    `DELETE /auth/households/{id}`, via `HouseholdService#deleteHousehold`);
    (3) overige lidmaatschappen beëindigen (de huishoudens zelf blijven
    bestaan); (4) openstaande wachtwoordreset-/e-mailwijzigingsmachtigingen
    opruimen; (5) het account zelf verwijderen (allergenen en
    te-avoid-producten zijn element collections en verdwijnen mee).
    Onbekende user → `404 RESOURCE_NOT_FOUND`.
  - **Frontend (Flutter):** `AuthService.deleteAccount()` + een
    "Account verwijderen"-sectie op de profielpagina (destructieve stijl,
    bevestigingsdialoog met duidelijke waarschuwing). Op succes: tokens +
    sessie worden gewist → de app herbouwt **automatisch** terug naar het
    loginscherm (zelfde mechanisme als `logout()`, géén expliciete
    navigatie). Op `409`: de Nederlandse servermelding (benoemt de
    betrokken huishoudens) wordt getoond; er is niets gewist en de sessie
    blijft intact.
  - **Tests:** auth-service +4 integratietests (Testcontainers/Postgres):
    enige lid → cascade + account weg + refresh ingetrokken · eigenaar met
    andere leden → `409` + niets gewist · buitenlands lidmaatschap →
    beëindigd + account weg · onbekende user → `404`. `mvn verify` groen
    (88/88). Frontend +2 widgettests (204 → uitgelogd op het loginscherm ·
    409 → melding getoond, nog ingelogd). `flutter analyze` + `flutter test`
    groen (130/130).
- **0.1.19** (2026-12-14) — **Opslaglocaties: fysieke locatie (ruimte) + unieke identiteit `(naam, ruimte)` per huishouden (§6).**
  Meerdere toestellen van hetzelfde type in verschillende ruimtes
  (bijv. twee vriezers: een in de keuken, één in de bijkeuken) worden nu
  onderscheiden.
  - **Model** (`StorageLocation`): nieuw veld `physicalLocation` (ruimte,
    bijv. "keuken", "gang", "bijkeuken"). `type` blijft een **label**;
    `name` is de naam van het toestel. `physicalLocation` is **verplicht**
    bij `POST /stock/locations` (missend/leeg → `400 VALIDATION_ERROR` met
    `details.physicalLocation`).
  - **Unieke identiteit (v0.1.19):** `(name, physicalLocation)` is per
    huishouden uniek (case-insensitief). Dezelfde **naam** mag wél in een
    **andere** ruimte; in dezelfde ruimte niet → `409 CONFLICT` (Nederlandse
    melding, toont naam + ruimte). De server toetst case-insensitief én
    houdt een DB-unique-index `(household_id, name, physical_location)` aan
    als race-afvanger (concurrente exacte dupes → `409`, niet `500`).
  - **PATCH** `/stock/locations/{id}`: `physicalLocation` optioneel
    (alleen meegegeven velden); elke mutatie van `name` óf `physicalLocation`
    wordt opnieuw getoetst tegen de unieke-regel (het item zelf telt niet
    mee) → `409` bij een dubbel.
  - **Sortering** `GET /stock/locations`: eerst fysieke locatie, daarna naam
    (apparaten per ruimte bij elkaar).
  - **Tests:** +6 (unit + integratie) — 409 bij dubbel (naam + ruimte),
    zelfde naam in andere ruimte mag, PATCH-naar-dubbel → 409, validatie
    verplichte ruimte. `mvn verify` groen (36/36).
  - **Frontend (Flutter):** `StorageLocation`-model + service +
    toevoeg-/bewerkdialoog collecten nu de fysieke locatie (verplicht);
    de kaart toont `ruimte · type`; de verwijderdialoog noemt de ruimte.
- **0.1.17** (2026-12-14) — **Uitnodigingsacceptatie herwerkt naar het reset-patroon:
  code + e-mailadres, en de backend maakt nooit een account aan (§3).**
  - `POST /auth/households/{id}/invitations` (OWNER of MEMBER): de uitnodiging
    krijgt naast de link-token een **6-cijferige code** (TTL 72h; in de DB alleen
    de SHA-256-hashes van token én code — zelfde opbouw als de reset-codes,
    v0.1.8). De e-mail via de **mail-service** bevat: deep-link
    `{BASE_URL}/invite/{token}`, een **QR-code van die link** en de **code**.
    Retour ongewijzigd: `{invitationId, email, expiresAt}`.
  - `POST /auth/invitations/accept` is nu **geauthenticeerd** (was publiek
    met `password?`). Body: `{token}` (deep-link/QR) **óf** `{code, email}`
    (de code mét e-mailbinding — code van ander adres → zelfde `404`, géén
    leak; geen veld of onvolledige combinatie → `400 VALIDATION_ERROR`).
    De **aanroeper** (gateway-header `X-User-Id`) wordt als `MEMBER` aan het
    huishouden van de uitnodiging toegevoegd — de server maakt **nooit** een
    account aan (de app is vóór acceptatie altijd ingelogd: deep-link-flow
    = eerst inloggen/registreren, daarna de link volgen; code-flow = al
    ingelogd). Onbekend/introkken → `404` · verlopen → `410 GONE` ·
    al geaccepteerd of al lid → `409 CONFLICT`. Retour ongewijzigd:
    **login-payload** (tokens voor het uitgenodigde huishouden).
  - Gateway: `/auth/invitations/accept` uit de unsecure-list gehaald
    (`AuthWebFilter`); de call vereist nu de sessie. De setup-sessie
    (geen huishouden) volstaat — `X-User-Id` is er al in.
  - **Frontend**: `SetupPage` verdwijnt — na inloggen routeert de app:
    **0 huishoudens → direct het instellingen-scherm** (nieuw account óf
    uit het laatste huishouden gestapt/verwijderd; daar zitten "Nieuw
    huishouden aanmaken" en "Ik heb een uitnodiging" — zodra er weer een
    huishouden is schakelt de app terug naar het dashboard); **2+ →
    eenmalige keuze** op het dashboard (`HomePage`, lijst verdwijnt daarna,
    wisselen gaat via de instellingen); **1 → actieve huishoudenskaart**.
    Onderbalk op het dashboard met Home + Instellingen.
    "Ik heb een uitnodiging" (instellingen): e-mailadres + 6-cijferige
    code → acceptatie voor het ingelogde account. Deep-link
    `…/invite/{token}` opent een dedicated `InvitePage`: niet ingelogd →
    haltscherm (eerst inloggen/registreren, daarna de acceptatie);
    ingelogd → één druk accepteert met de token.
  - **Android deep link**: `AndroidManifest.xml` krijgt intent-filters voor
    `…/invite/{token}` (dev-default `http://localhost` + `kitchensync://`
    scheme, zelfde patroon als de reset-link v0.1.4) — zonder die filters
    opende Android de link in de browser i.p.v. de app.
- **0.1.18** (2026-12-14) — **stock-service geïmplementeerd: opslaglocaties + voorraad met Inname-flow (§6).**
  De endpoints bestonden al in het contract maar de service was een leeg
  scaffold — de app kreeg `404`'s op het opslaglocaties-scherm. Nu compleet:
  - **Opslaglocaties** (`/stock/locations`): CRUD per huishouden
    (`X-Household-Id` uit de gateway-headers, nooit de body). `DELETE` op
    een locatie die nog voorraad bevat → `409 CONFLICT` (Nederlandse
    melding; de app toont die als snackbar). `PATCH` = alleen meegegeven
    velden.
  - **Voorraad** (`/stock/inventory`): CRUD + filters
    (`locationId`, `staged`, `expiringWithin`, `search`) +
    `/expiring?days=` (default uit `stock.expiry-warning-days`, dev 7;
    inclusief al verlopen — die gaan het hardst weg). Sortering:
    snelst verlopend eerst (zonder verval achteraan), daarna nieuwste
    eerst.
  - **Inname / staging:** `locationId` is nu **optioneel** bij
    `POST /stock/inventory` — afwezig = het item ligt nog **niet weggezet**
    (bijv. net uit de winkel). De Inname is géén entiteit en géén
    systeem-locatie: het is de toestand `locationId = null`. Sorteren =
    `PATCH` met `locationId`; terugbrengen = `PATCH {staged: true}`
    (wint van `locationId`). `?staged=true|false` filtert.
  - **Consume** (`POST /stock/inventory/{id}/consume`): zonder
    `quantityText` = volledig verbruiken (`204`, item verdwijnt); met
    `quantityText` = deels verbruiken — het veld is de **overgebleven**
    hoeveelheid (vrije tekst; de server rekent niet) → `200` + item.
  - **Tenancy & fouten:** buiten-jouw-tenant = `404` (anti-lek) op alle
    endpoints; ontbrekende `X-User-Id`/`X-Household-Id` =
    `401 UNAUTHENTICATED`; foutformaat strikt §1.1. `locationId`-referenties
    (create/patch) buiten het huishouden → `404`.
  - **Cascade:** nieuw intern endpoint
    `DELETE /stock/internal/households/{id}` (door auth-service's
    `HouseholdCascadeClient` bij `DELETE /auth/households/{id}`, §3):
    wist alle voorraad + locaties van het huishouden. Auth-service wordt
    in de infra compose aangemeld met
    `CASCADE_BASE_URLS=http://stock-service:8084`.
  - **Tests:** 19 unit (Mockito) + 11 integratie (Testcontainers, echte
    Postgres 16) — CRUD, tenancy-isolatie, 409, Inname-flow, consume,
    expiring, cascade. `mvn verify` groen.
- **0.1.16** (2026-12-13) — **Feature 27, stap 3: "te vermijden producten" in het volwassenenprofiel (§3, §4).**
  - **§3 `GET /auth/me`:** nieuw veld `avoidProducts: [productId]` —
    **globale** product-ids uit de catalogus (§4, v0.1.15). Ongevalideerde,
    ondoorzichtig bewaarde ids, zelfde conventie als `allergens` (de toonbare
    naam haalt de app uit de catalogus).
  - **§3 `PATCH /auth/me`:** `avoidProducts` met dezelfde tri-state als
    `allergens`: `null`/ontbrend = ongewijzigd, `[]` = alle wissen. DB
    (auth-service, Postgres): element collection `user_avoid_products`
    (spiegel van `user_allergens`); geen migratie nodig voor bestaande
    rijen (lijst ontbrend = leeg).
  - **§4 `GET /recipes/products`:** nieuwe query-param
    **`scope=global|household`** (vóór: altijd globale + eigen huishoud
    samen). `scope=global` = uitsluitend ge-seedde producten;
    `scope=household` = uitsluitend eigen (onder `X-Household-Id`; zonder
    header = lege resultaat, géén fout); onbekende waarde →
    `400 VALIDATION_ERROR`. Zodat pagina-aantallen correct blijven voor
    een scoped picker.
  - **Frontend (Flutter):** nieuw profielgedeelte "Te vermijden producten"
    onder Allergieën (chips + "Producten beheren") met een nieuwe
    bottom-sheet picker: **server-side zoek** (`?search=`, debounce 350 ms)
    + **paginatie** (scrollen laadt volgende pagina; `totalElements` in
    footer) + categoriefilters (`GET /recipes/product-categories`).
    Alleen `scope=global` — huishoud-producten horen niet in het profiel.
    `patchMe` stuurt `avoidProducts` alleen bij wijziging.
  - **Niet mee:** `avoidProducts` op kindprofielen (bewust uitgesteld;
    `ChildProfile`/`MemberDto` ongewijzigd) en `avoidProducts` in
    `POST /ai/generate-recipe` (stap 4, zie `AI_use.md`).
- **0.1.15** (2026-12-13) — **Productcatalogus verplaatst: stock-service → recipe-service (§6 → §4).**
  De catalogus is domeindata van het voedsel (allergenen, recepten) en hoort
  dus bij recipe-service; stock-service blijft een pure tenant-service met
  **géén** client naar recipe-service. Feature 27 ("te vermijden producten")
  bouwt de profiel-picker op deze product-ids.
  - **Nieuw in §4:** modellen `Product` + `ProductCategory` (ge-seed:
    30 producten in 10 categorieën, met EU-14-allergenen, eenheid +
    verpakkingsvarianten `units[]`, foto-ref, opslagregels `storage`
    = voorstel voor de vervaldatum; globale producten deterministische
    UUIDs, alleen-lezen) en 6 endpoints: `GET/POST /recipes/products`,
    `GET/PATCH/DELETE /recipes/products/{id}`,
    `GET /recipes/product-categories`. Tenancy: lijst = globale + eigen
    huishouden; PATCH/DELETE alleen eigen; **globaal of andermans = `404`**
    (anti-lek); DELETE = **soft-delete** (referenties drijven niet);
    onbekende `category` bij POST → `400 VALIDATION_ERROR`.
  - **Gevallen uit §6:** model `CatalogItem` en endpoint
    `GET /stock/catalog`. Verwijzingen naar de catalogus in §4 (recept-
    ingredienten), §5 (boodschappenlijst, missing-items) en §6 (voorraad)
    heten nu `productId` (vóór: `catalogItemId`) en wijzen naar §4.
  - **§7:** de 30 catalogus-foto's zijn ge-seedde tegels op
    `public/catalog/{slug}.png` (file-service zet ze bij opstart,
    idempotent; de `photoRef` van de ge-seedde producten wijst daarop).
  - **Niet mee:** `avoidProducts` in het profiel + de "te vermijden"-picker
    (Feature 27, stap 3) — stap 1 ("eigen allergieën" afgeschaft) en
    stap 2 (deze catalogus) staan hierboven.
- **0.1.14** (2026-12-13) — **"Eigen allergieën" (vrije tekst) afgeschaft (§3, §8).**
  Allergenen in het profiel zijn nu uitsluitend **masterlist-ids**
  (`GET /recipes/allergens`, EU-14) — het `customText`-veld bestaat niet
  meer. Allergenen waren al masterlist-gebaseerd (Feature 21); de
  vrij-tekst-uitbreiding werd afgeschaft vóórdat Feature 27 de
  "te vermijden producten"-keus opbouwt (een tweede picker op
  **product**-ids, zie `AI_use.md`).
  - `GET /auth/me` + `PATCH /auth/me`: `allergens` is nu een eenvoudige
    **string-lijst** van masterlist-ids (`["gluten", "sesam"]`) i.p.v.
    `[{allergenId?, customText?}]`. `null` = ongewijzigd, `[]` = alle
    allergenen wissen (onveranderd). Lege/blank waarden worden
    genegeerd. De toonbare naam haalt de app uit de masterlist.
  - `GET /auth/households/{id}/members` + kindprofielen: zelfde
    vereenvoudigde lijst (`MemberDto`/`ChildDto`).
  - `POST /ai/generate-recipe`: `avoidAllergens: [allergenId]` (vóór:
    `[id|customText]`).
  - DB (auth-service): de `custom_text`-kolom in `user_allergens` /
    `child_allergens` wordt niet meer gebruikt; de tabellen houden één
    kolom `allergen_id`. (Gehistoriseerde `custom_text`-waarden worden
    bij de volgende `PATCH` weggeschreven; een expliciete
    data-migratie is niet nodig omdat de kolommen nullable waren en
    alleen `allergen_id` voor de app betekenisvol is.)
- **0.1.13** (2026-12-13) — **E-mailadres wijzigen via verificatie (§3).**
  Nieuwe blokkende flow, 1-op-1 naar de wachtwoord-reset (v0.1.8), met twee
  bewust andere regels: (1) de e-mail is de **login-identiteit** → de
  verificatie gaat naar het **nieuwe** adres en een succesvolle bevestiging
  trekt **alle** refresh-sessies in (op elk apparaat opnieuw inloggen);
  (2) in tegenstelling tot de reset-flow (anti-lek) is er wél een **echte
  bestaan-check**: nieuw adres al in gebruik → direct `409 CONFLICT`,
  eigen adres → `400 VALIDATION_ERROR`.
  - `POST /auth/me/email-change` (auth): `{newEmail}` → `202` + `message`;
    wijzigingsrecord (link-token 256-bit + 6-cijferige code, TTL, in de DB
    alleen de SHA-256-hashes) + e-mail via de relay (template
    `email-change`: link `{BASE_URL}/verify-email/{token}` + code).
  - `POST /auth/email-change/verify-code` (publiek): `{newEmail, code}` —
    code én nieuw adres vormen samen de check (code van ander adres →
    zelfde `404`, géén leak); op succes `200` met de **gemitte token**.
  - `POST /auth/email-change/confirm` (publiek): `{token}` → `204`;
    link-token óf gemitte code-token (één record, éénmalig); re-check bij
    bevestiging: adres intussen ingepakt → `409`; e-mail gewijzigd + alle
    refresh-sessies van de user ingetroken.
  - `GET /auth/email-change/{token}/status` (publiek): read-only
    statuscheck (`204` geldig · `404` onbekend · `410 GONE` verlopen ·
    `409` al gebruikt; geen effect) — de app valideert de link vóórdat de
    gebruiker bevestigt (zelfde aanpak als de reset-status, v0.1.5).
  - **`PATCH /auth/me` verliest de e-mail** (vóór: `email` kon mee; nu:
    naam/avatarRef/allergenen/`birthDate` alleen). Frontend: het
    e-mailveld op het profielscherm is read-only; wijzigen via een
    2-staps dialoog (nieuw adres → code) of via de verificatielink
    (deep link `…/verify-email/{token}` → bevestigingsscherm).
  - Gateway: `verify-code` + `confirm` + `status` unsecure;
    `POST /auth/me/email-change` blijft auth'd.
- **0.1.12** (2026-12-12) — **Geboortedatum in het gebruikersprofiel (§3).**
  `GET /auth/me` bevat nu een optionele `birthDate`
  (`YYYY-MM-DD` of `null`) naast e-mail/naam/`avatarRef`/allergenen.
  `PATCH /auth/me` accepteert `birthDate` als **string** met de
  tri-state-conventie die `name`/`avatarRef` al gebruiken:
  ontbrend of `null` = ongewijzigd, `""` = wissen, anders een ISO-datum —
  ongeldige datum → `400 VALIDATION_ERROR`. Auth-service: kolom
  `birth_date` op `users` (JPA `ddl-auto: update`); kolom is nullable en
  optioneel (geen bestaande data verandert).
- **0.1.11** (2026-12-12) — **Allergen-masterlist operationeel (recipe-service §4).**
  `GET /recipes/allergens` is nu implementeerbaar: recipe-service seedt bij
  opstart de **EU-14** allergenen in MongoDB (idempotent; bestaande items
  blijven onaangetast) en levert de lijst op in de catalogusvolgorde.
  Model `Allergen { id, name, examples[] }` — **ids zijn leesbare slugs**
  (bv. `gluten`, `sesam`), bewuste uitzondering op de UUID-conventie van §1
  (stabiele, ge-seede masterlist; leesbaar in profiel- en receptdata).
  `examples` = voorbeelden voor de app-tooltip (bv. `noten` →
  "Amandel, Hazelnoot, …"). Endpoint vereist een geldige sessie
  (`X-User-Id` uit de gateway; ontbrekend → `401 UNAUTHENTICATED`).
  Dit is de bron voor de allergen-dropdowns van gebruikers- en
  kindprofielen (§3).
- **0.1.10** (2026-12-12) — **E-mailberichten op template-basis + bijlagen in de relay.**
  De mailinhoud wordt niet meer als Java-string-geconcateneer in de
  genererende service, maar komt uit **templates** in de callende
  (genererende) service — voor nu auth-service:
  `templates/mail/{naam}.text` (plain, altijd) + `{naam}.html` (optioneel)
  + het onderwerp in `mail-templates.properties`
  (`mail.{naam}.subject=...`). Variabelen/conditionals via Thymeleaf
  (`[[${var}]]` in tekst, `th:if`/`th:src` in attributen; de `.text`-
  bestanden worden als HTML geparsed zodat `th:block` werkt).
  `MailTemplates.render(naam, vars)` + `MailClient.sendTemplate(...)`
  vervangen de inline-strings in `PasswordResetService`/`InvitationService`.
  De **mail-service blijft een dunne, template-vrije SMTP-relay** (caller
  rendert, relay stuurt). Nieuw in de relay (API.md §9):
  `POST /mail/send` accepteert `attachments: [{fileName, contentType?,
  contentId?, base64}]` — met `contentId` een **inline**-bijlage
  (`cid:{contentId}` in html; gebruikt door het mail-logo), anders bijlage;
  met bijlagen → `multipart/mixed`; ongeldige base64 → `400
  VALIDATION_ERROR`. De reset-e-mail gebruikt de nieuwe ontwerptemplate (knop + QR + 6-cijferige code + logo-afbeelding via `cid:logo`); de **QR-code wordt daarnaast als gewone bijlage meegegeven** (`qr.png`) — sommige providers (o.a. Google) strippen ingebedde data-URI's, de losse bijlage blijft dan nog scaneerbaar.
- **0.1.9** (2026-12-12) — **Reset-status herkent de gemitte token + actievere 404-melding.**
  `GET /auth/password-reset/{token}/status` herkent nu **zowel** de
  link-token **als** de gemitte code-token (zelfde regels als `confirm`) —
  eerder faalde de statuscheck op een gemitte code-token met 404 "Deze
  link is niet (meer) geldig." terwijl de token voor `confirm` wél werkte
  (tablet-bug). De `404`-melding van `verify-code` (onbekende code óf
  code vervangen door een nieuw verzoek) is nu actieverbeterd:
  "Deze code is niet (meer) geldig. Vul de meest recente code uit de
  reset-e-mail in of vraag een nieuwe aan." — de app toont die tekst
  direct in de "Wachtwoord vergeten"-dialoog.
- **0.1.8** (2026-12-12) — **6-cijferige reset-code + e-mailbinding, server munt token.**
  De reset-e-mail bevat nu ook een **6-cijferige code**. De code heeft
  lage entropie en is daarom **nooit direct een machtiging**:
  `POST /auth/password-reset/verify-code` (publiek) neemt `{email, code}` —
  de code wordt alleen geaccepteerd als ze geldig is en **tot dit
  e-mailadres hoort** (code van ander adres → zelfde `404`, géén leak;
  `410` verlopen · `409` al gebruikt · `400` onjuiste vorm) — en keert op
  succes `200` met de **gemitte token** terug (high-entropy, dezelfde
  machtigingsvorm als de link). `POST /auth/password-reset/confirm` blijft
  `{token, newPassword}`: de token is de link-token óf de gemitte
  code-token (één record, éénmalig). Frontend: het reset-scherm toont de
  token **niet** (reeds verkregen via link/QR of code-check); de
  "Wachtwoord vergeten"-dialoog toont na verzenden een code-veld — een
  geldige code (gecheckt met het e-mailadres van stap 1) opent het
  reset-scherm met de gemitte token. Gateway: `verify-code` unsecure.
- **0.1.7** (2026-12-12) — **Nieuwe mail-service (dunne SMTP-relay) + e-mail via de relay.**
  Nieuw 8e service `backend/mail-service` (port **8087**, intern-only) met
  `POST /mail/send {to, subject, text, html?}` — synchrones verzenden:
  `200` afgegeven · `400 VALIDATION_ERROR` · `502 SMTP_ERROR` · `500 INTERNAL`
  (zelfde foutformaat §1.1). De gateway **routeert `/mail` géén**; de relay
  is alleen op het interne netwerk bereikbaar. `auth-service` stuurt al zijn
  e-mail (reset + uitnodigingen) nu via de relay — `spring-boot-starter-mail`
  en `spring.mail.*` uit auth-service; QR-generatie blijft in auth-service.
  De caller blijft best-effort (een relay-storing faalt het request níet).
  Nummering: mail-service = §9; gateway → §10; SSE → §11.
- **0.1.6** (2026-12-12) — **Reset-e-mail met QR-code + token handmatig invoerbaar.**
  De reset-e-mail bevat nu naast de link ook een **QR-code** (PNG in de
  e-mail, content = dezelfde link `{BASE_URL}/reset-password/{token}`) —
  scannen opent de link (deep link) in de app. Frontend: het
  reset-scherm toont het **token-veld nu altijd** (deep-link: geprefilled
  en bewerkbaar, handmatig: leeg), geplaatst **onder** de
  status-/info-balk — de user kan een foutieve of afgekapte token
  corrigeren zonder opnieuw aan te vragen. Wachtwoordvelden +
  reset-knop blijven afgezet tot de ingevoerde token de statuscheck
  (`…/status`) doorstaat. API's zelf ongewijzigd.
- **0.1.5** (2026-12-12) — **Reset-link statuscheck vóór invoer.** Nieuw
  `GET /auth/password-reset/{token}/status` (publiek; `204` geldig ·
  `404` onbekend · `410 GONE` verlopen · `409 CONFLICT` al gebruikt —
  zelfde codes én Nederlandse messages als `confirm`; read-only, geen body,
  link wordt niet opgebruikt). Doel: de app toont een al-gebruikte of
  verlopen link **vóór**dat de gebruiker een nieuw wachtwoord intypt.
  Gateway: route unsecure.
- **0.1.4** (2026-12-12) — **Wachtwoord vergeten (e-mailflow).** Nieuw
  `POST /auth/password-reset/request` (publiek; `{email}` → altijd `202`,
  dezelfde `message` — anti-lek; bij bekend adres: token TTL 1 uur,
  alleen SHA-256-hash opgeslagen, e-mail via Mailpit met link
  `{BASE_URL}/reset-password/{token}`) en
  `POST /auth/password-reset/confirm` (publiek; `{token, newPassword}` →
  `204`; 404 onbekend · 410 verlopen · 409 al gebruikt · 400 wachtwoord-regels;
  succes = nieuw wachtwoord + token gebruikt + **alle** refresh-sessies van de
  user ingetrokken). Gateway: beide routes unsecure. Config: `RESET_TTL`
  (default `PT1H`) + `BASE_URL` (default `http://localhost:3000`; dezelfde gezamenlijke base-URL).
- **0.1.3** (2026-12-11) — Login-flow met **setup-sessies**: `POST /auth/login` geeft bij
  **0 of 2+** huishoudens tokens **zonder** `householdId`/`householdRole`-claims
  (met exact 1 direct een huishoudensgebonden sessie); de app kiest daarna: aanmaken
  (`POST /auth/households` → nu **login-payload**, tokens voor het nieuwe huishouden),
  uitnodiging accepteren (`POST /auth/invitations/accept`) of kiezen
  (`POST /auth/switch`). `GET /auth/households` mag leeg zijn; `POST /auth/logout`
  invalideert ook de setup-sessie; refresh mag `householdId: null` meesturen (setup).
  Gateway accepteert tokens zonder huishouden-claims (alleen `X-User-Id` doorgeven).
- **0.1.2** (2026-12-11) — Gateway: auth-flow operationeel (RS256-verificatie +
  token-strippen + tenant-headers, transparent refresh via interne `POST /auth/refresh`,
  `POST /auth/refresh` publiek onbereikbaar, rate-limiting mét `X-RateLimit-Remaining`-header).
  §9 SSE-bullet aangepast: SCG 5.x behandelt een gezette `response-timeout` (ook `0s`) als
  deadline op de response — de gateway stelt die daarom niet meer in (afwezig = onbeperkt).
- **0.1.1** (2026-12-11) — auth-service §3 volledig geïmplementeerd: ledenoverzicht, lid-verwijderen, atomaire owner-overdracht, uitnodigingen (± e-mail via Mailpit), acceptatie-retour = login-payload, kindprofielen, huishouden cascade-delete (interne calls `DELETE {base}/internal/households/{id}`).
- **0.1** (2026-12-11) — Initieel contract: alle services, auth+rotatie-flow, tenancy, kookflow, ratings/allergenen, media, AI-proxy, SSE.
