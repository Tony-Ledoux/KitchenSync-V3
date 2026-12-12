# mail-service

E-mail-relay: de **enige SMTP-verbinding** in de stack. Elke service mailt via
`POST /mail/send` met afgemaakte inhoud (plain text + optioneel HTML +
optionele bijlagen, v0.1.10) — zó zonder eigen SMTP-config. De relay blijft
**template-vrij**: de callende service rendert zelf (auth-service doet dat
sinds v0.1.10 uit `templates/mail/*` + `mail-templates.properties`) en
stuurt de afgemaakte inhoud door. Nu de callende service: auth-service
(wachtwoord-reset + uitnodigingen, best-effort).

Alleen **intern** bereikbaar (kitchensync-internal netwerk; de gateway
routeert `/mail` niet) — er zijn geen app-gebruikers die rechtstreeks mailen.

## Endpoint (zie `docs/API.md` §9)

- `POST /mail/send` — `{to, subject, text, html?, attachments?}` → `200` verzonden ·
  `400 VALIDATION_ERROR` (veldfout, o.a. ongeldige base64 bijlage) ·
  `502 SMTP_ERROR` (versturen mislukt)
- `attachments` (v0.1.10): `[{fileName, contentType?, contentId?, base64}]` —
  met `contentId` een **inline**-bijlage (`cid:{contentId}` in html; bv. het
  mail-logo), anders gewone bijlage; met bijlagen → `multipart/mixed`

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
