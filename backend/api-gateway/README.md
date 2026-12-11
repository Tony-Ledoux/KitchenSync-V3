# api-gateway

De enkele ingang van de applicatie. **Spring Cloud Gateway 5 (WebFlux)** op
`:8080`. Roost naar de zes services, verifieert de **RS256** access-token met de
**publieke** key, **stript** het token en vervoert de identiteit als headers
(`X-User-Id`, `X-Household-Id`, `X-Household-Role`).

## Kerngedrag

- **Unsecure routes** (zonder token): `POST /auth/register`, `POST /auth/login`,
  `POST /auth/invitations/accept`.
- **Transparent refresh**: is de access-token verlopen maar de signature geldig, dan
  roept de gateway intern `POST auth-service/auth/refresh` aan. De service roteert de
  refresh-token; de nieuwe access + refresh gaan terug in response-headers
  (`X-Access-Token` / `X-Refresh-Token`).
- **Reuse-detectie**: een al-rotated refresh die opnieuw komt → alle sessies van die
  user+huishouden vallen weg, `401 SESSION_COMPROMISED`.
- **Rate limiting**: in-memory fixed window per user (fallback per IP),
  `429 + Retry-After`, response-header `X-RateLimit-Remaining`.
- **SSE**: géén `response-timeout` instellen — in SCG 5.x is een gezette waarde
  (ook `0s`) een harde deadline op de volledige response; afwezig = onbeperkt,
  zodat de boodschappenstream open mag blijven.

## Routes

| Prefix | Doel |
|---|---|
| `/auth/**` | auth-service :8081 |
| `/recipes/**` | recipe-service :8082 |
| `/planning/**` | planning-service :8083 |
| `/stock/**` | stock-service :8084 |
| `/files/**` | file-service :8085 |
| `/ai/**` | ai-service :8086 |

## Bouwen & draaien

```bash
mvn verify                 # unit-tests (mock auth-client)
docker compose up --build  # standalone gateway
```

## Variabelen

| Env | Default | Omschrijving |
|---|---|---|
| `AUTH_URI` … `AI_URI` | `http://localhost:808x` | Doel-URIs per service |
| `AUTH_REFRESH_URL` | `http://auth-service:8081/auth/refresh` | Intern refresh-endpoint |
| `JWT_PUBLIC_KEY_FILE` | — | PEM **publieke** key (alleen verificatie) |
| `RATE_LIMIT_RPM` | `120` | Requests per minuut per user |

## Secrets

Alleen de **publieke** key (niet-secret, mag in de repo). De private key zit
uitsluitend in auth-service.
