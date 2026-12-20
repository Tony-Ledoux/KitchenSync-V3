# Contributing — planning-service

Weekplannen, aanwezigheid en boodschappenlijsten. Zie `README.md` voor endpoints en variabelen, `../../docs/API.md`
voor het API-contract (bron van waarheid) en `../../AGENTS.md` voor de
hardnekkige regels (tenancy op `householdId`, tenant-context alleen via
gateway-headers, foutformaat §1.1, geen secrets in de repo).

## Bouwen en testen

Shell: **bash (WSL)**. Maven via de repo-script of de wrapper:

```bash
bash scripts/run-mvn.sh planning-service verify   # Checkstyle + unit- + integratietests
./mvnw -B verify                        # zelfde, via de Maven Wrapper
```

`verify` draait ook Checkstyle (`checkstyle.xml`); die moet groen zijn voor
een push. De Docker-image bouwt de CI-workflow
`.github/workflows/planning-service.yml` (alleen bij wijziging aan deze service of als
er nog geen image in GHCR staat).

## Docker (lokaal)

```bash
docker compose up --build   # vanuit deze map: service + eigen datastores
```

## Voordat je pusht

- Pas `../../docs/API.md` en de code tegelijk aan als het contract wijzigt.
- Geen `Authorization` verwerken (de gateway stript die); geen
  tenant-context uit de request-body.
- Nieuwe env-vars ook in `.env.example` en `README.md` zetten.

## Branch protection

`main`/`master` is een protected branch: directe pushes zijn niet
toegestaan, er is een pull request vereist en de CI (lint + tests) moet
groen zijn vóór merge. Werk dus in een branch en open een PR.
