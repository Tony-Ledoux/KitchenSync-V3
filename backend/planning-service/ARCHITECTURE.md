# Architectuur — planning-service

Weekplannen, aanwezigheid, deterministische weekmenu-generator,
boodschappenlijst met SSE-live-sync en missing-items.

## Componenten

- `web/` — controllers voor week, week-menu, meals, presence,
  shoppinglist (incl. `GET /planning/shoppinglist/events`, SSE) en
  missing-items.
- `service/` — weekmenu-generator (deterministisch, gewicht voor
  verjaardagen en variatie-straf), shoppinglist- en missing-items-logica.
- `client/` — downstream-calls naar auth, stock en recipe.
- Store: Postgres `planningdb`.

## Flows

1. De weekmenu-generator stelt een hoofd + dessert samen op basis van
   aanwezigheid, allergieën en voorraad.
2. `apply` zet het voorstel om naar concrete maaltijden.
3. De boodschappenlijst wordt live gesynchroniseerd via SSE.

## Regels

- Generator is deterministisch: dezelfde input geeft hetzelfde voorstel.
- Tenancy via gateway-headers; missing-items worden berekend tegen de
  voorraad van hetzelfde huishouden.
