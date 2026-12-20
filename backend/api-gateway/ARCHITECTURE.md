# Architectuur — api-gateway

Enige ingang van de stack (WebFlux, Spring Cloud Gateway 5.x). Er zijn
geen controllers: routes staan in `application.yml`
(`spring.cloud.gateway.server.webflux.routes`).

## Componenten

- `web/` — fout-formattering (`WebErrors`, contract `docs/API.md §1.1`).
- `security/` — RS256-verificatie met de publieke key, token-strippen,
  tenant-headers (`X-User-Id`, `X-Household-Id`, `X-Household-Role`).
- `service/` — transparent refresh via de interne
  `POST /auth/refresh` (nooit publiek routebaar), rate limiting (fixed
  window, in-memory).

## Flows

1. Client stuurt een request met access-token naar de gateway.
2. De gateway verifieert het token (publieke key) en stript
   `Authorization` volledig.
3. Bij een verlopen token roept de gateway intern `auth-service` aan voor
   een nieuwe access-token (refresh-rotatie + reuse-detectie in auth).
4. De route wordt doorgeleid met tenant-headers; downstream-services
   vertrouwen die headers blind.

## Regels

- Geen response-timeout op het httpclient (nodig voor SSE).
- CORS alleen voor lokale browser-testing; native clients gebruiken
  geen preflight.
