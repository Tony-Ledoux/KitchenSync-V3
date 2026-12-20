# Security Policy — planning-service

## Kwetsbaarheid melden

Meld beveiligingsproblemen via **GitHub Security Advisories** (private
vulnerability reporting) op de KitchenSync-repository, of via een
privébericht aan de eigenaar. Open geen openbare issue voor
kwetsbaarheden.

## Scope

Alle code en configuratie in deze service-map, inclusief `Dockerfile` en
`application.yml`. Kwetsbaarheden in de gateway of andere services vallen
onder de security-policy van die service.

## Omgaan met secrets

Geen secrets in de repo of in issues: alleen dev-defaults in
`application.yml` en `.env.example`. Echte sleutels via `.env`
(ge-ignored) of de omgeving. Verdachte sleutels onmiddellijk roteren.

## Reactie

Bevestiging binnen enkele dagen; fixes worden zo snel mogelijk in de
volgende release opgenomen. Credit wordt vermeld tenzij de melder dat
afwijst.
