package be.kitchensync.gateway;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.reactive.server.WebTestClient;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * CORS is configured for local/browser testing (see docs/API.md §9).
 * Preflights are answered by the gateway without touching downstream services.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class CorsFilterTest {

    @DynamicPropertySource
    static void jwtProps(DynamicPropertyRegistry registry) {
        registry.add("auth.jwt.public-key", () -> TestKeys.PUBLIC_PEM);
    }

    @Value("${local.server.port}")
    private int port;

    private WebTestClient client;

    @BeforeEach
    void setUp() {
        client = WebTestClient.bindToServer().baseUrl("http://localhost:" + port).build();
    }

    @Test
    void preflightFromAllowedOriginIsAccepted() {
        client.options().uri("/auth/login")
                .header("Origin", "http://localhost:3000")
                .header("Access-Control-Request-Method", "POST")
                .header("Access-Control-Request-Headers", "content-type")
                .exchange()
                .expectStatus().isOk()
                .expectHeader().valueEquals("Access-Control-Allow-Origin", "http://localhost:3000")
                .expectHeader().valueEquals("Access-Control-Allow-Methods",
                        "GET,POST,PUT,PATCH,DELETE,OPTIONS,HEAD");
    }

    @Test
    void preflightAcceptsTokenHeaders() {
        // Spring eechoot de *gevraagde* headers terug; een niet-toegestane header
        // komt dan NIET terug in Access-Control-Allow-Headers en de browser
        // blokkeert de echte request (CORS-fout). Vraag dus alle app-headers op
        // om te bewijzen dat de app (browser) ze mag sturen.
        client.options().uri("/auth/login")
                .header("Origin", "http://localhost:3000")
                .header("Access-Control-Request-Method", "POST")
                .header("Access-Control-Request-Headers",
                        "authorization, x-refresh-token, content-type, x-request-id")
                .exchange()
                .expectStatus().isOk()
                .expectHeader().values("Access-Control-Allow-Headers", values ->
                        assertThat(values)
                                .anySatisfy(v -> assertThat(v.toLowerCase()).contains("authorization"))
                                .anySatisfy(v -> assertThat(v.toLowerCase()).contains("x-refresh-token"))
                                .anySatisfy(v -> assertThat(v.toLowerCase()).contains("x-request-id")));
    }

    @Test
    void preflightRejectsLlmHeaders() {
        // De BYO-per-request modus is opgeheven (API.md §8): de LLM-instelling
        // komt uitsluitend uit de opgeslagen huishoudens-instelling. De
        // X-Llm-*-headers horen dus NIET in allowed-headers — een preflight die
        // ze vraagt, wordt geweigerd (403) in plaats van ze te echoën.
        client.options().uri("/ai/generate-recipe")
                .header("Origin", "http://localhost:3000")
                .header("Access-Control-Request-Method", "POST")
                .header("Access-Control-Request-Headers",
                        "x-llm-base-url, x-llm-api-key, x-llm-model")
                .exchange()
                .expectStatus().isForbidden();
    }

    @Test
    void preflightAcceptsRequestIdHeader() {
        // Regressie (AI-recepten, API.md §8 v0.1.27): de app stuurt bij
        // POST /ai/generate-recipe een X-Request-Id-header (cancel-correlatie).
        // Ontbreekt die in gateway.cors.allowed-headers, dan eechoot de
        // preflight hem niet terug en blokkeert de browser de echte request —
        // in de Flutter-web-app verscheen dat als onmiddellijke "CORS-fout";
        // native clients (tablet) sturen géén preflight en werkten gewoon.
        client.options().uri("/ai/generate-recipe")
                .header("Origin", "http://localhost:3000")
                .header("Access-Control-Request-Method", "POST")
                .header("Access-Control-Request-Headers",
                        "authorization, x-refresh-token, content-type, x-request-id")
                .exchange()
                .expectStatus().isOk()
                .expectHeader().values("Access-Control-Allow-Headers", values ->
                        assertThat(values)
                                .anySatisfy(v -> assertThat(v.toLowerCase()).contains("x-request-id")));
    }

    @Test
    void preflightFromUnknownOriginIsRejected() {
        client.options().uri("/auth/login")
                .header("Origin", "https://evil.example")
                .header("Access-Control-Request-Method", "POST")
                .exchange()
                .expectStatus().isForbidden();
    }

    @Test
    void simpleRequestFromAllowedOriginCarriesCorsHeaders() {
        // 404/503 is hier onbelangrijk: de header-check gaat vóór de route-resolutie
        client.get().uri("/auth/me")
                .header("Origin", "http://localhost:3000")
                .exchange()
                .expectHeader().valueEquals("Access-Control-Allow-Origin", "http://localhost:3000")
                .expectHeader().values("Access-Control-Expose-Headers", values ->
                        assertThat(values)
                                .anySatisfy(v -> assertThat(v.toLowerCase())
                                        .contains("x-access-token")
                                        .contains("x-refresh-token")));
    }
}
