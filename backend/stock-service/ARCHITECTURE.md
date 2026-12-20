# Architectuur — stock-service

Opslaglocaties en voorraad: inname, hoeveelheden/eenheden, verval,
thaw/refreeze, consume/split en discard-statistieken.

## Componenten

- `web/` — controllers voor locaties en inventory (inname, consume,
  split, vervalwaarschuwingen, discard-stats).
- `service/` — voorraaddomein-logica (verval, ontdooien, splitsen).
- Store: Postgres `stockdb`.

## Flows

1. Inname registreert een voorraadtijd met locatie, hoeveelheid en
   vervaldatum.
2. `consume` verbruikt een hoeveelheid; `split` deelt een tijd in twee.
3. Vervalwaarschuwingen worden berekend op basis van de configuratie.

## Regels

- Elke voorraadtijd hoort bij één huishouden (gateway-headers).
- Verwijderen van een locatie met voorraad wordt geblokkeerd.
