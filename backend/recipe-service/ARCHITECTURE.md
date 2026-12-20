# Architectuur — recipe-service

Voedseldomein: allergen-masterlist (EU-14), productcatalogus (40
globale producten / 8 categorieën), globale receptencatalogus (10,
alleen-lezen) en huishoud-recepten met ratings.

## Componenten

- `web/` — controllers voor allergens, producten, productcategorieën,
  recepten en ratings.
- `service/` — catalogus- en ratings-logica; ratings "namens kind"
  verifiëren kindprofielen via auth-service.
- Store: MongoDB.

## Flows

1. Producten en recepten worden beheerd per huishouden; de catalogus
   blijft globaal en alleen-lezen.
2. Ratings worden opgeslagen per profiel; de gemiddelde rating wordt
   apart berekend.

## Regels

- Allergenen volgen de EU-14-lijst.
- Geen fork van recepten: aanpassing maakt een nieuw recept.
