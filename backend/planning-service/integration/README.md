# Integratietests — planning-service

De integratietests van deze service draaien als `*IntegrationTest`
onder `src/test/java` en gebruiken **Testcontainers** (echte Postgres /
MongoDB / RustFS) — ze draaien mee met `mvn verify`:

```bash
bash scripts/run-mvn.sh planning-service verify
```

De smoke-test hiernaast draait de service op met `docker compose` en
verifieert de health-endpoint end-to-end:

```bash
bash integration/smoke.sh
```

Die smoke-test is geen vervanging voor de integratietests, maar een
extra eind-na-end controle van de Docker-build.
