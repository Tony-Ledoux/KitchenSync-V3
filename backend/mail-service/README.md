# mail-service

E-mail-relay: de **enige SMTP-verbinding** in de stack. Elke service mailt via
`POST /mail/send` met afgemaakte inhoud (plain text + optioneel HTML) — zó
zonder eigen SMTP-config. Nu de callende service: auth-service
(wachtwoord-reset + uitnodigingen, best-effort).

Alleen **intern** bereikbaar (kitchensync-internal netwerk; de gateway
routeert `/mail` niet) — er zijn geen app-gebruikers die rechtstreeks mailen.

## Endpoint (zie `docs/API.md` §9)

- `POST /mail/send` — `{to, subject, text, html?}` → `200` verzonden ·
  `400 VALIDATION_ERROR` (veldfout) · `502 SMTP_ERROR` (versturen mislukt)

## Bouwen & draaien

```bash
mvn verify                 # unit + integration (JavaMailSender gemockt)
docker compose up --build  # standalone: relay + Mailpit-inbox op :8025
```

| Onderdeel | Port |
|---|---|
| mail-service | 8087 |
| mailpit (SMTP / inbox) | 1025 / 8025 (alleen standalone) |

## Variabelen

| Env | Default | Omschrijving |
|---|---|---|
| `MAIL_HOST` | `localhost` | SMTP-server (dev: `mailpit`) |
| `MAIL_PORT` | `1025` | SMTP-poort |

## Secrets

Alleen de SMTP-credentials — in dev (Mailpit) niet nodig. Productie:
`MAIL_HOST`/`MAIL_PORT` (+ optioneel `MAIL_USERNAME`/`MAIL_PASSWORD`)
via `.env`, nooit in de repo.
