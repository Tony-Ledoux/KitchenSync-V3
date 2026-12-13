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
  en de web-starter heet `spring-boot-starter-webmvc` (niet `-web`). De gateway
  (`spring-cloud-gateway-server-webflux`) heeft **wel** `spring-boot-starter-webflux`
  expliciet nodig — het komt niet meer transitief mee.
- **Tests:** unit (JUnit 5 + Mockito/AssertJ) + integration (Testcontainers, echte
  Postgres/Mongo). Nieuwe code zonder test = niet compleet.
- **Mockito-agent in `pom.xml`** (elke service!): Mockito's inline mock-maker mag geen
  *self-attach* meer — de JDK schrapt dynamische agent-loading in toekomstige releases en
  Mockito waarschuwt: *"Mockito is currently self-attaching to enable the inline-mock-maker"*.
  Oplossing = mockito-core als Java-agent meegeven aan surefire; het jar heeft
  `Premain-Class: org.mockito.internal.PremainAttach`, de versie komt uit de
  spring-boot-starter-parent BOM (`${mockito.version}`):
  ```xml
  <build>
    <plugins>
      <plugin>
        <groupId>org.apache.maven.plugins</groupId>
        <artifactId>maven-surefire-plugin</artifactId>
        <configuration>
          <argLine>-javaagent:${settings.localRepository}/org/mockito/mockito-core/${mockito.version}/mockito-core-${mockito.version}.jar</argLine>
        </configuration>
      </plugin>
    </plugins>
  </build>
  ```
  (Voldoet ook aan de aanbeveling uit Mockito's eigen javadoc. Niet `mockito-subclass`
  als mock-maker forceren: dan verliest de code de inline-mock-maker die het BOM default is.)
- **Docker:** elke service heeft zijn eigen `Dockerfile` + `docker-compose.yml` + `README.md` in de servicedir (build-context = servicedir).
- **Frontend:** Flutter/Dart; afbeeldingen via `image_picker` + compressie (≤8MB, JPG/PNG).

## Bouw & draaien

> **Shell: géén PowerShell — gebruik bash (WSL).** De outer-shell is
> PowerShell 5.1 en breek commando's met spaces-in-paths, `$variabelen` en
> geneste quotes (het split/de-expandeert ze). Alle shell-commando's
> (mvn, docker, test, scripts) lopen daarom via bash in WSL; inline
> `bash -c '...'` mag alleen voor eenvoudige one-liners zonder spaties in
> paden — voor alles anders: **schrijf een scriptje en voer dat uit**
> (scriptbestanden worden niet door de outer-shell geparst).
>
> **Maven:** `bash scripts/run-mvn.sh <service> [args]`
> (bv. `bash scripts/run-mvn.sh auth-service verify`). Het script cd't naar
> de servicedir en roept `scripts/run-mvn.bat` via `cmd.exe` aan, want:
> - de JDK is een **Windows**-JDK (Eclipse Temurin 21 =
>   `C:\Program Files\Eclipse Adoptium\jdk-21.0.13.10002-hotspot`, alleen
>   `java.exe` — WSL resolveert `java` daar níet automatisch);
> - de Windows-omgeving heeft een **kapotte JAVA_HOME**
>   (`Microsoft/jdk-17.0.21.21-hotspot` — bestaat niet), dus de .bat zet
>   JAVA_HOME zelf, per proces;
> - het POSIX `mvn`-script (`/mnt/c/Maven/bin/mvn`) werkt níet onder WSL:
>   het roept de Windows-`java.exe` op met WSL-paths die die niet kan lezen.
>
> **Flutter:** `bash scripts/run-flutter.sh frontend <args>`
> (bv. `... analyze`, `... test`, `... pub get`). De Flutter SDK is een
> **Windows**-SDK (`C:\dev\flutter`, alleen `dart.exe`/`flutter.bat`) → de
> bash-shims werken niet; `flutter.bat` via `cmd.exe` wel.
>
> Docker draait in WSL (`/var/run/docker.sock`) — Testcontainers werken
> rechtstreeks.

```bash
cd backend/<service> && mvn verify             # per service (8 onafhankelijke modules, géén root pom)
cd infra   && docker compose up --build -d     # volledige stack (netwerken: kitchensync-internal / kitchensync-edge)
java scripts/GenerateKeys.java                 # RS256 dev-keys (infra/keys/) — OS-agnostic (pure JDK)
```

Docker: elke service heeft zijn **eigen** `Dockerfile`, `docker-compose.yml` en `README.md`
in de servicedir. Build-context is de servicedir zelf. `infra/docker-compose.yml`
is de opties voor de volledige stack (alle services + datastores op eigen netwerken).

## Definities van done (per feature)

- Endpoint in `docs/API.md` + implementatie + tenancy-check + tests (unit of integration)
- Foutcodes conform het contract
- Entry in `AI_use.md` (wat AI, wat mens)
- `mvn verify` groen
