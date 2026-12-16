package be.kitchensync.gateway.service;

import be.kitchensync.gateway.config.RefreshProperties;
import be.kitchensync.gateway.web.GatewayAuthException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Component;
import org.springframework.web.reactive.function.client.WebClient;
import reactor.core.publisher.Mono;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.json.JsonMapper;

import java.util.Map;

/**
 * Interne refresh-call (API.md §2.2): de gateway is de <b>enige</b>
 * aanroeper van {@code POST /auth/refresh} — het endpoint zelf is niet
 * publiek routeerbaar. De nieuwe token-pair komt terug in de body
 * (zelfde vorm als de auth-service's {@code TokenPairResponse}).
 *
 * <p>Reactief (geen {@code block()}): deze call wordt gemaakt vanaf de
 * WebFlux-event-loop van de gateway, waar blokkeren niet mag — een
 * {@code block()} daar gooit direct een {@link IllegalStateException}.
 */
@Component
public class RefreshClient {

    private static final Logger log = LoggerFactory.getLogger(RefreshClient.class);

    /** Outcome van de refresh-call. */
    public record Outcome(boolean ok, int status, String code, String message,
                          String accessToken, String refreshToken) {

        static Outcome success(String accessToken, String refreshToken) {
            return new Outcome(true, 200, null, null, accessToken, refreshToken);
        }

        static Outcome failure(int status, String code, String message) {
            return new Outcome(false, status, code, message, null, null);
        }
    }

    private final WebClient webClient;
    private final String refreshUrl;
    // Jackson 3 (tools.jackson): ObjectMapper is hier een interface —
    // JsonMapper is de concrete implementatie.
    private final ObjectMapper mapper = new JsonMapper();

    public RefreshClient(RefreshProperties properties) {
        this.refreshUrl = properties.url();
        this.webClient = WebClient.builder().build();
    }

    /**
     * @return de nieuwe token-pair bij succes; anders het status+code+message
     *         dat de auth-service heeft geantwoord (401 SESSION_EXPIRED /
     *         SESSION_COMPROMISED / UNAUTHENTICATED). Verbindingsproblemen
     *         en onleesbare success-bodies worden een 500 INTERNAL.
     */
    public Mono<Outcome> refresh(String userId, String householdId, String refreshToken) {
        // HashMap (niet Map.of): een setup-sessie stuurt householdId=null mee.
        Map<String, String> refreshBody = new java.util.HashMap<>();
        refreshBody.put("userId", userId);
        refreshBody.put("householdId", householdId);
        refreshBody.put("refreshToken", refreshToken);
        return webClient.post()
                .uri(refreshUrl)
                .header("Content-Type", "application/json")
                .bodyValue(refreshBody)
                .exchangeToMono(resp -> {
                    int status = resp.statusCode().value();
                    return resp.bodyToMono(String.class)
                            .defaultIfEmpty("")
                            .map(body -> toOutcome(status, body));
                })
                .onErrorResume(e -> {
                    if (e instanceof GatewayAuthException) {
                        return Mono.error(e);
                    }
                    log.warn("Interne refresh-call naar {} mislukt: {}", refreshUrl, e.getMessage());
                    return Mono.error(new GatewayAuthException(500, "INTERNAL",
                            "De sessie-verlenging is mislukt — probeer het opnieuw."));
                });
    }

    private Outcome toOutcome(int status, String body) {
        JsonNode node;
        try {
            node = body.isEmpty() ? null : mapper.readTree(body);
        } catch (Exception e) {
            node = null;
        }
        if (status >= 200 && status < 300) {
            if (node == null) {
                throw new GatewayAuthException(500, "INTERNAL",
                        "De sessie-verlenging is mislukt — probeer het opnieuw.");
            }
            String access = node.path("accessToken").asString("");
            String refresh = node.path("refreshToken").asString("");
            if (access.isEmpty() || refresh.isEmpty()) {
                throw new GatewayAuthException(500, "INTERNAL",
                        "De sessie-verlenging is mislukt — probeer het opnieuw.");
            }
            return Outcome.success(access, refresh);
        }
        // Auth-service-fout doorgeven in het contract-formaat (§1.1).
        int mapped = status;
        String code = node != null ? node.path("code").asString("UNAUTHENTICATED") : "UNAUTHENTICATED";
        String message = node != null
                ? node.path("message").asString("De sessie is niet (meer) geldig — log opnieuw in.")
                : "De sessie is niet (meer) geldig — log opnieuw in.";
        if (mapped < 400 || mapped >= 500) {
            mapped = HttpStatus.UNAUTHORIZED.value();
            code = "UNAUTHENTICATED";
        }
        return Outcome.failure(mapped, code, message);
    }
}
