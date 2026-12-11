package be.kitchensync.gateway.filter;

import be.kitchensync.gateway.jwt.JwtVerifier;
import be.kitchensync.gateway.service.FixedWindowRateLimiter;
import be.kitchensync.gateway.web.WebErrors;
import org.springframework.core.Ordered;
import org.springframework.core.annotation.Order;
import org.springframework.http.server.reactive.ServerHttpRequest;
import org.springframework.stereotype.Component;
import org.springframework.web.server.ServerWebExchange;
import org.springframework.web.server.WebFilter;
import org.springframework.web.server.WebFilterChain;
import reactor.core.publisher.Mono;

/**
 * Rate limiting (API.md §9): in-memory fixed window, default
 * <b>120 req/min per user</b> (fallback per IP) — instelbaar via env
 * ({@code RATE_LIMIT_RPM}, {@code RATE_LIMIT_WINDOW}). Overschrijding →
 * {@code 429} + {@code Retry-After} (seconden) met het contract-foutformaat.
 *
 * <p>Key-afleiding: {@code user:<sub>} als de Bearer-token (signature-geldig,
 * ook verlopen) gelezen kan worden, anders {@code ip:<remoteAddr>}.
 */
@Component
@Order(Ordered.HIGHEST_PRECEDENCE + 1) // ná CORS, vóór de auth-filter
public class RateLimitWebFilter implements WebFilter {

    private final FixedWindowRateLimiter limiter;
    private final JwtVerifier verifier;

    public RateLimitWebFilter(FixedWindowRateLimiter limiter, JwtVerifier verifier) {
        this.limiter = limiter;
        this.verifier = verifier;
    }

    @Override
    public Mono<Void> filter(ServerWebExchange exchange, WebFilterChain chain) {
        FixedWindowRateLimiter.Result result = limiter.tryAcquire(key(exchange.getRequest()));
        // Header op de response (vóórdat die wordt verzonden), ook bij 429 (0).
        exchange.getResponse().getHeaders().set("X-RateLimit-Remaining",
                String.valueOf(result.remaining()));
        if (result.allowed()) {
            return chain.filter(exchange);
        }
        return WebErrors.write(exchange, 429, "RATE_LIMITED",
                "Te veel verzoeken op korte tijd — probeer het over een moment opnieuw.",
                result.retryAfterSeconds());
    }

    /** Per user (token-claims) met fallback per IP — API.md §9. */
    private String key(ServerHttpRequest request) {
        String auth = request.getHeaders().getFirst("Authorization");
        if (auth != null && auth.startsWith("Bearer ")) {
            try {
                return "user:" + verifier.parse(auth.substring("Bearer ".length()).trim()).userId();
            } catch (Exception e) {
                // Ongeldige token: de auth-filter antwoort; hier gewoon per IP limiëren.
            }
        }
        var addr = request.getRemoteAddress();
        return "ip:" + (addr == null ? "unknown" : addr.getAddress().getHostAddress());
    }
}
