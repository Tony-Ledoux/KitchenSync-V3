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
- Per service: `application.yml` met env-overwritable config, smoke-test; één gedeelde
  `backend/Dockerfile` (build-context = modulemap).
- `infra/docker-compose.yml` (3× Postgres 16, Mongo 8, RustFS 1.0.7, Mailpit) op eigen
  netwerken (`kitchensync-internal` / `kitchensync-edge`) + `.env.example`.
- `scripts/generate-keys.sh` (RS256 keypair).
- GitHub Actions: `build+test` (per module), `docker-images` (matrix), `compose-config`.
- `AGENTS.md`, `README.md`, dit bestand.

**Mens:**
- Keuze Spring Boot 4 (versie 4.0.10 geverifieerd op Maven Central; Gateway 5.x property-naming
  gecontroleerd via de `spring-configuration-metadata.json` uit de publicatie).
- Strenge instructie: géén root pom (onafhankelijke modules) en compose op eigen netwerken.
- Goedgekeurde structuur (zie Feature 0).

**Status:** scaffold — smoke-tests; echte unit + integration tests volgen per feature (Testcontainers).
