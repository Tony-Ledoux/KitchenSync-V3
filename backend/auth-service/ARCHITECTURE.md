# Architectuur — auth-service

Identiteit en tenancy: accounts, huishoudens (tenants), lidmaatschap,
kindprofielen, uitnodigingen en JWT-issue (access + roterende refresh).

## Componenten

- `web/` — controllers voor register/login/refresh/logout, `/me`,
  huishoudens, uitnodigingen, kindprofielen, wachtwoord-reset en
  e-mailwijziging.
- `service/` — domeinlogica, refresh-rotatie en reuse-detectie
  (hergebruik van een al-geroteerde token invalideert alle sessies).
- `mail/` — templates en verzending via de mail-service (SMTP-relay).
- Store: Postgres `authdb`.

## Flows

1. Registreren/inloggen levert een access-token + refresh-token op.
2. Refresh roept een nieuwe access-token op en roteert de refresh-token.
3. Wachtwoord-reset en e-mailwijziging lopen via 6-cijferige codes en
   tokens in mails van de relay.
4. Uitnodigingen geven een huishouden-lidmaatschap via acceptatie.

## Regels

- De privé RS256-key staat alleen hier; de gateway krijgt alleen de
  publieke key.
- Buiten-jouw-tenant = `404`.
