# Architectuur — mail-service

Dunne SMTP-relay: de enige SMTP-verbinding in de stack. Geen
gateway-route; alleen intern bereikbaar (auth-service stuurt ernaartoe
via `POST /mail/send`).

## Componenten

- `web/` — `MailController` met `POST /mail/send` (text en optioneel
  html, met bijlagen).
- `service/` — `MailRelayService`: synchroniseert de SMTP-call en
  rapporteert best-effort aan de caller.

## Flows

1. auth-service stuurt een e-mail met template-inhoud via de relay.
2. De relay stuurt de mail via de geconfigureerde SMTP-server
   (dev: Mailpit op het interne netwerk).

## Regels

- Geen template-logica in de relay: templates leven bij de caller.
- Fouten bij verzending blokkeren de caller-flow niet (best-effort).
