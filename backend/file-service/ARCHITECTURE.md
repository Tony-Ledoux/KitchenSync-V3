# Architectuur — file-service

Media-upload/download/delete naar RustFS (S3-compatibel). De gateway
routeert `/files/**`; de service controleert de tenant op het pad.

## Componenten

- `web/` — `FileController`: upload (multipart, JPG/PNG, max 8 MB),
  download en delete op sleutels met huishouden-prefix.
- `store/` — S3-client (`S3MediaStore`) met endpoint/region/keys uit
  de configuratie.
- Seed-logica — catalogus-tegels en recept-afbeeldingen bij opstart
  (uitschakelbaar via `CATALOG_PHOTOS_SEED` / `RECIPE_PHOTOS_SEED`).

## Flows

1. Client uploadt via de gateway; de service valideert content-type en
   grootte en schrijft naar de bucket onder de huishoudens-key.
2. Downloads en deletes controleren dat de key bij het huishouden uit de
   gateway-headers hoort.

## Regels

- Geen publiek schrijfpad buiten het eigen huishouden.
- Sleutels nooit vertalen naar andere tenants.
