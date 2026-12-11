package be.kitchensync.gateway;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.reactive.server.WebTestClient;

/**
 * Rate limiting door de gateway (API.md §9): de limiet komt uit env
 * ({@code RATE_LIMIT_RPM}, hier via de gekoppelde property
 * {@code auth.ratelimit.requests-per-window}); de 4e request binnen het
 * venster krijgt {@code 429 + Retry-After} + het contract-foutformaat.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT, properties = {
        "auth.ratelimit.requests-per-window=3",
        "auth.ratelimit.window=PT1M",
})
class RateLimitGatewayTest {

    @DynamicPropertySource
    static void jwtProps(DynamicPropertyRegistry registry) {
        registry.add("auth.jwt.public-key", () -> TestKeys.PUBLIC_PEM);
        registry.add("AUTH_URI", () -> "http://127.0.0.1:9"); // onbereikbaar: mag niet gecontacteerd worden
    }

    @Value("${local.server.port}")
    private int port;

    private WebTestClient client;

    @BeforeEach
    void setUp() {
        client = WebTestClient.bindToServer().baseUrl("http://localhost:" + port).build();
    }

    @Test
    void fourthRequestWithinWindowIs429WithRetryAfter() {
        String token = "Bearer " + TestKeys.validToken("u-1", "h-1", "OWNER");

        for (int i = 1; i <= 3; i++) {
            // Stub onbereikbaar → gateway-fout (5xx), maar de request is WEL
            // door de limiter toegelaten (geen 429). X-RateLimit-Remaining
            // telt af (API.md §9).
            int remaining = 3 - i;
            client.get().uri("/auth/me").header("Authorization", token)
                    .exchange()
                    .expectStatus().is5xxServerError()
                    .expectHeader().value("X-RateLimit-Remaining", value ->
                            org.assertj.core.api.Assertions.assertThat(Integer.parseInt(value)).isEqualTo(remaining));
        }

        client.get().uri("/auth/me").header("Authorization", token)
                .exchange()
                .expectStatus().isEqualTo(429)
                .expectHeader().value("Retry-After", value ->
                        org.assertj.core.api.Assertions.assertThat(Long.parseLong(value)).isGreaterThanOrEqualTo(1L))
                .expectHeader().valueEquals("X-RateLimit-Remaining", "0")
                .expectBody()
                .jsonPath("$.code").isEqualTo("RATE_LIMITED")
                .jsonPath("$.message").isNotEmpty();
    }

    @Test
    void publicRouteIsRateLimitedPerIpFallback() {
        for (int i = 1; i <= 3; i++) {
            client.post().uri("/auth/login")
                    .header("Content-Type", "application/json")
                    .bodyValue(java.util.Map.of("email", "x@y.be", "password", "w"))
                    .exchange()
                    .expectStatus().is5xxServerError();
        }

        client.post().uri("/auth/login")
                .header("Content-Type", "application/json")
                .bodyValue(java.util.Map.of("email", "x@y.be", "password", "w"))
                .exchange()
                .expectStatus().isEqualTo(429)
                .expectHeader().exists("Retry-After")
                .expectBody()
                .jsonPath("$.code").isEqualTo("RATE_LIMITED");
    }
}
