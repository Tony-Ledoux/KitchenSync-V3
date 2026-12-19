package be.kitchensync.gateway.filter;

import lombok.RequiredArgsConstructor;
import be.kitchensync.gateway.jwt.JwtVerifier;
import be.kitchensync.gateway.jwt.JwtVerifier.AccessToken;
import be.kitchensync.gateway.service.RefreshClient;
import be.kitchensync.gateway.web.GatewayAuthException;
import be.kitchensync.gateway.web.WebErrors;
import org.springframework.core.Ordered;
import org.springframework.core.annotation.Order;
import org.springframework.http.HttpHeaders;
import org.springframework.http.server.reactive.ServerHttpRequest;
import org.springframework.stereotype.Component;
import org.springframework.web.server.ServerWebExchange;
import org.springframework.web.server.WebFilter;
import org.springframework.web.server.WebFilterChain;
import reactor.core.publisher.Mono;

import java.util.Set;

/**
 * Auth-flow uit {@code docs/API.md §2.2} (gateway-managed refresh):
 *
 * <ol>
 *   <li>Access token geldig (RS256-signature + exp + issuer) → token en
 *       {@code X-Refresh-Token} <b>strippen</b>, tenant-headers meegeven
 *       ({@code X-User-Id}, {@code X-Household-Id}, {@code X-Household-Role}).</li>
 *   <li>Access token <b>verlopen</b> maar signature geldig → interne call
 *       {@code POST /auth/refresh}; succes → doorgesturen met de nieuwe
 *       tokens in response-headers ({@code X-Access-Token}/{@code X-Refresh-Token});
 *       falen → zelf antwoorden met de code van de auth-service
 *       (401 SESSION_EXPIRED / SESSION_COMPROMISED).</li>
 *   <li>{@code POST /auth/refresh} is <b>niet</b> publiek routeerbaar (404).</li>
 * </ol>
 *
 * <p>Unsecure (zonder token): {@code POST /auth/register}, {@code POST /auth/login},
 * {@code POST /auth/password-reset/request},
 * {@code POST /auth/password-reset/confirm},
 * {@code POST /auth/password-reset/verify-code} (v0.1.8 — code + e-mailadres
 * zijn de check, de server munt de token),
 * {@code GET /auth/password-reset/{token}/status} (v0.1.5 — de token zelf is de
 * machtiging),
 * {@code POST /auth/email-change/confirm},
 * {@code POST /auth/email-change/verify-code} (v0.1.13 — code + e-mailadres
 * zijn de check, de server munt de token),
 * {@code GET /auth/email-change/{token}/status} (v0.1.13 — de token zelf is
 * de machtiging) en {@code /actuator/**} (healthchecks).
 * Services zien <b>nooit</b> {@code Authorization} of de refresh-token
 * (AGENTS.md: token-strippen).
 */
@Component
@RequiredArgsConstructor
@Order(Ordered.HIGHEST_PRECEDENCE + 10) // ná de rate-limit-filter
public class AuthWebFilter implements WebFilter {

    // Opmerking v0.1.17: `/auth/invitations/accept` is hier GEEN — de acceptatie
    // is geauthenticeerd (X-User-Id uit de gateway is de aanroeper; de server
    // maakt geen account meer aan).
    private static final Set<String> PUBLIC_POST_PATHS = Set.of(
            "/auth/register",
            "/auth/login",
            "/auth/password-reset/request",
            "/auth/password-reset/confirm",
            "/auth/password-reset/verify-code",
            // E-mailadres wijzigen via verificatie (API.md v0.1.13):
            // de machtiging is de token (deep link) of code + e-mailadres.
            // POST /auth/me/email-change blijft auth'd (userId = X-User-Id).
            "/auth/email-change/confirm",
            "/auth/email-change/verify-code");

    /**
     * Publieke statuscheck (API.md v0.1.5). De token is base64url zonder
     * padding (bevat dus géén {@code /}), prefix + suffix is dubbelzinnig
     * niet: alles ertussen is de token.
     */
    private static final String RESET_STATUS_PREFIX = "/auth/password-reset/";
    private static final String RESET_STATUS_SUFFIX = "/status";

    /** Publieke statuscheck e-mail-wijziging (API.md v0.1.13; zelfde patroon). */
    private static final String EMAIL_CHANGE_STATUS_PREFIX = "/auth/email-change/";
    private static final String EMAIL_CHANGE_STATUS_SUFFIX = "/status";

    private final JwtVerifier verifier;
    private final RefreshClient refreshClient;



    @Override
    public Mono<Void> filter(ServerWebExchange exchange, WebFilterChain chain) {
        ServerHttpRequest request = exchange.getRequest();
        String method = request.getMethod().name();
        String path = request.getURI().getRawPath();

        // Publieke routes + healthchecks.
        if (path.startsWith("/actuator/")
                || (method.equals("POST") && PUBLIC_POST_PATHS.contains(path))
                || (method.equals("GET")
                        && path.startsWith(RESET_STATUS_PREFIX)
                        && path.endsWith(RESET_STATUS_SUFFIX))
                || (method.equals("GET")
                        && path.startsWith(EMAIL_CHANGE_STATUS_PREFIX)
                        && path.endsWith(EMAIL_CHANGE_STATUS_SUFFIX))) {
            return chain.filter(exchange);
        }

        // Het interne refresh-endpoint is per contract niet publiek bereikbaar.
        if (method.equals("POST") && path.equals("/auth/refresh")) {
            return WebErrors.write(exchange, 404, "RESOURCE_NOT_FOUND",
                    "Dit endpoint is niet publiek bereikbaar.");
        }

        String authHeader = request.getHeaders().getFirst(HttpHeaders.AUTHORIZATION);
        if (authHeader == null || !authHeader.startsWith("Bearer ")) {
            return WebErrors.write(exchange, 401, "UNAUTHENTICATED",
                    "Ontbrekende access token — log eerst aan.");
        }
        String token = authHeader.substring("Bearer ".length()).trim();

        AccessToken access;
        try {
            access = verifier.parse(token);
        } catch (GatewayAuthException e) {
            return WebErrors.write(exchange, e.getStatus(), e.getCode(), e.getMessage());
        }

        if (!access.expired()) {
            return chain.filter(exchange.mutate().request(stripAndAnnotate(request, access)).build());
        }

        // Verlopen maar geldig-gehandte → refresh-flow (§2.2, stap 2).
        String refreshToken = request.getHeaders().getFirst("X-Refresh-Token");
        if (refreshToken == null || refreshToken.isBlank()) {
            return WebErrors.write(exchange, 401, "SESSION_EXPIRED",
                    "Je sessie is verlopen — log opnieuw in.");
        }

        // Reactieve compositie: de refresh-call mag de event-loop niet blokkeren
        // (een block() op een WebFlux-thread gooit direct een IllegalStateException).
        return refreshClient.refresh(access.userId(), access.householdId(), refreshToken)
                .flatMap(outcome -> {
                    if (!outcome.ok()) {
                        return WebErrors.write(exchange, outcome.status(), outcome.code(), outcome.message());
                    }
                    // De nieuwe access token is autoritatief: de auth-service
                    // her-checkt het lidmaatschap en mint met de actuele rol.
                    // Annoteren met de VERLOPEN token zou een (bijv.)
                    // gedemote gebruikers één request met de oude rol doorgeven.
                    AccessToken fresh;
                    try {
                        fresh = verifier.parse(outcome.accessToken());
                    } catch (GatewayAuthException e) {
                        return WebErrors.write(exchange, 500, "INTERNAL",
                                "De sessie-verlenging is mislukt — probeer het opnieuw.");
                    }
                    // Nieuwe tokens terug in response-headers (API.md §2.2 — de app
                    // vervangt beide). De response is hier nog niet verzonden.
                    exchange.getResponse().getHeaders().set("X-Access-Token", outcome.accessToken());
                    exchange.getResponse().getHeaders().set("X-Refresh-Token", outcome.refreshToken());
                    return chain.filter(exchange.mutate().request(stripAndAnnotate(request, fresh)).build());
                })
                .onErrorResume(GatewayAuthException.class, e ->
                        WebErrors.write(exchange, e.getStatus(), e.getCode(), e.getMessage()));
    }

    /**
     * Token-strippen (AGENTS.md): de downstream services zien nooit
     * {@code Authorization} of {@code X-Refresh-Token}; de tenant-context
     * komt uitsluitend via de gateway-headers.
     */
    private ServerHttpRequest stripAndAnnotate(ServerHttpRequest request, AccessToken access) {
        return request.mutate().headers(headers -> {
            headers.remove(HttpHeaders.AUTHORIZATION);
            headers.remove("X-Refresh-Token");
            // Huishouden-headers ALTIJD eerst weghalen: een client-meegegeven
            // X-Household-Id/-Role mag nooit doorvliegen — de token-claims
            // (of hun afwezigheid) zijn de enige bron van waarheid. Zonder
            // deze remove kon een setup-sessie een vervalst huishouden door
            // de gateway smokkelen (AGENTS.md: tenant-context alleen uit
            // gateway-headers).
            headers.remove("X-Household-Id");
            headers.remove("X-Household-Role");
            headers.set("X-User-Id", access.userId());
            // Setup-sessie (API.md §2.1): géén huishouden-claims → géén huishouden-headers.
            if (access.householdId() != null) {
                headers.set("X-Household-Id", access.householdId());
            }
            if (access.householdRole() != null) {
                headers.set("X-Household-Role", access.householdRole());
            }
        }).build();
    }
}
