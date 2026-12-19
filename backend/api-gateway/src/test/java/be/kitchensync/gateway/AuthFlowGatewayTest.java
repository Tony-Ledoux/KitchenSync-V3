package be.kitchensync.gateway;

import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.reactive.server.WebTestClient;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.json.JsonMapper;

import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.atomic.AtomicReference;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Auth-flow van de gateway (API.md §2.2): token-strippen + tenant-headers,
 * transparent refresh op verlopen token (response-headers), doorgeef van
 * auth-service-foutcodes (SESSION_COMPROMISED), publieke routes en het
 * geblokkeerde {@code POST /auth/refresh}.
 *
 * <p>De auth-service wordt nagebootst door een lokale HTTP-stub (zelfde
 * contract: {@code /auth/refresh} + JSON-echo van de meegekregen headers).
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class AuthFlowGatewayTest {

    static final String USER_ID = "11111111-1111-4111-8111-111111111111";
    static final String HOUSEHOLD_ID = "22222222-2222-4222-8222-222222222222";
    static final AtomicReference<String> LAST_REFRESH_BODY = new AtomicReference<>();

    static final ObjectMapper MAPPER = new JsonMapper();
    static final HttpServer STUB;
    static final int STUB_PORT;

    // De stub MOET draaien vóórdat de Spring-context de route-URI's leest
    // (@DynamicPropertySource wordt tijdens context-init geëvalueerd), dus
    // class-init (statisch) in plaats van @BeforeAll.
    static {
        HttpServer server;
        try {
            server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
            server.createContext("/", exchange -> {
                try {
                    // Altijd het body LEZEN vóór de response: een ongelezen body
                    // op een keep-alive-verbinding verpest de volgende request.
                    byte[] body = exchange.getRequestBody().readAllBytes();
                    if (exchange.getRequestURI().getPath().equals("/auth/refresh")) {
                        handleRefresh(exchange, body);
                        return;
                    }
                    // Overige routes: echo de ontvangen headers als JSON-object
                    // (bewijs van strippen + tenant-headers). sun.net.httpserver's
                    // Headers is Iterable, geen Map — dus eerst converteren.
                    Map<String, Object> out = new HashMap<>();
                    out.put("headers", new HashMap<>(exchange.getRequestHeaders()));
                    send(exchange, 200, out);
                } catch (java.io.IOException e) {
                    throw new RuntimeException(e);
                }
            });
            server.start();
        } catch (java.io.IOException e) {
            throw new IllegalStateException("Kan de auth-service-stub niet starten", e);
        }
        STUB = server;
        STUB_PORT = server.getAddress().getPort();
    }

    @AfterAll
    static void stopStub() {
        STUB.stop(0);
    }

    private static void handleRefresh(com.sun.net.httpserver.HttpExchange exchange, byte[] rawBody) throws java.io.IOException {
        String body = new String(rawBody, StandardCharsets.UTF_8);
        LAST_REFRESH_BODY.set(body);
        if (body.contains("good-refresh")) {
            Map<String, Object> out = Map.of(
                    "accessToken", TestKeys.validToken(USER_ID, HOUSEHOLD_ID, "OWNER"),
                    "refreshToken", "rotated-refresh");
            send(exchange, 200, out);
        } else if (body.contains("demoted-refresh")) {
            // Auth-service mint met de actuele rol (OWNER → MEMBER): de gateway
            // moet de request met de NIEUWE claims annoteren, niet met de oude.
            Map<String, Object> out = Map.of(
                    "accessToken", TestKeys.validToken(USER_ID, HOUSEHOLD_ID, "MEMBER"),
                    "refreshToken", "rotated-refresh");
            send(exchange, 200, out);
        } else if (body.contains("reused-refresh")) {
            Map<String, Object> out = Map.of(
                    "code", "SESSION_COMPROMISED",
                    "message", "Een hergebruikte refresh token is gedetecteerd; je bent op alle apparaten uitgelogd.");
            send(exchange, 401, out);
        } else {
            Map<String, Object> out = Map.of(
                    "code", "SESSION_EXPIRED",
                    "message", "Je sessie is verlopen — log opnieuw in.");
            send(exchange, 401, out);
        }
    }

    private static void send(com.sun.net.httpserver.HttpExchange exchange, int status, Object payload)
            throws java.io.IOException {
        byte[] bytes = MAPPER.writeValueAsBytes(payload);
        exchange.getResponseHeaders().set("Content-Type", "application/json");
        exchange.sendResponseHeaders(status, bytes.length);
        try (OutputStream os = exchange.getResponseBody()) {
            os.write(bytes);
        }
    }

    @DynamicPropertySource
    static void props(DynamicPropertyRegistry registry) {
        registry.add("auth.jwt.public-key", () -> TestKeys.PUBLIC_PEM);
        registry.add("auth.refresh.url", () -> "http://127.0.0.1:" + STUB_PORT + "/auth/refresh");
        registry.add("AUTH_URI", () -> "http://127.0.0.1:" + STUB_PORT);
        registry.add("RECIPE_URI", () -> "http://127.0.0.1:" + STUB_PORT);
        registry.add("auth.ratelimit.requests-per-window", () -> "1000000");
    }

    @Value("${local.server.port}")
    private int port;

    private WebTestClient client;

    @BeforeEach
    void setUp() {
        LAST_REFRESH_BODY.set(null);
        client = WebTestClient.bindToServer().baseUrl("http://localhost:" + port).build();
    }

    // ── Geldige token: strippen + tenant-headers ─────────────────────

    @Test
    void validTokenIsForwardedWithTenantHeadersAndTokensStripped() throws Exception {
        JsonNode echoed = get("/recipes/whatever",
                Map.of("Authorization", "Bearer " + TestKeys.validToken(USER_ID, HOUSEHOLD_ID, "OWNER"),
                       "X-Refresh-Token", "client-refresh-secret"));

        // Header-namen zijn case-insensitief; de echo-stub normaliseert ze
        // naar lowercase (sun.net.httpserver) — dus case-insensitief checken.
        Map<String, JsonNode> headers = lowerCasedHeaders(echoed.path("headers"));
        assertThat(headers.get("x-user-id").toString()).contains(USER_ID);
        assertThat(headers.get("x-household-id").toString()).contains(HOUSEHOLD_ID);
        assertThat(headers.get("x-household-role").toString()).contains("OWNER");
        // Token-strippen (AGENTS.md): services zien nooit Authorization / X-Refresh-Token.
        assertThat(headers.containsKey("authorization")).isFalse();
        assertThat(headers.containsKey("x-refresh-token")).isFalse();
    }

    @Test
    void setupTokenIsForwardedWithUserHeaderOnly() throws Exception {
        // Setup-sessie (API.md §2.1): token zonder householdId/householdRole.
        JsonNode echoed = get("/auth/households",
                Map.of("Authorization", "Bearer " + TestKeys.setupToken(USER_ID),
                       "X-Refresh-Token", "client-refresh-secret"));

        Map<String, JsonNode> headers = lowerCasedHeaders(echoed.path("headers"));
        assertThat(headers.get("x-user-id").toString()).contains(USER_ID);
        // Géén huishouden-headers (de claims zaten er niet in).
        assertThat(headers.containsKey("x-household-id")).isFalse();
        assertThat(headers.containsKey("x-household-role")).isFalse();
        // Token-strippen geldt ook hier.
        assertThat(headers.containsKey("authorization")).isFalse();
        assertThat(headers.containsKey("x-refresh-token")).isFalse();
    }

    // ── Vervalste tenant-headers (regressie: stripAndAnnotate) ────────

    @Test
    void setupTokenWithForgedHouseholdHeadersIsStripped() throws Exception {
        // Setup-sessie (geen huishouden-claims) + client-meegegeven
        // X-Household-Id/-Role: die vervalste headers mogen NIET doorvliegen
        // — alleen de token-claims zijn de bron van waarheid.
        JsonNode echoed = get("/auth/households",
                Map.of("Authorization", "Bearer " + TestKeys.setupToken(USER_ID),
                        "X-Refresh-Token", "client-refresh-secret",
                        "X-Household-Id", "99999999-9999-4999-8999-999999999999",
                        "X-Household-Role", "OWNER"));

        Map<String, JsonNode> headers = lowerCasedHeaders(echoed.path("headers"));
        assertThat(headers.get("x-user-id").toString()).contains(USER_ID);
        assertThat(headers.containsKey("x-household-id")).isFalse();
        assertThat(headers.containsKey("x-household-role")).isFalse();
    }

    @Test
    void validTokenWithForgedHouseholdHeadersUsesTokenClaims() throws Exception {
        // Geldige token met eigen huishouden + vervalste headers: de
        // downstream moet de TOKEN-claims zien, niet de client-waarden.
        JsonNode echoed = get("/recipes/whatever",
                Map.of("Authorization", "Bearer " + TestKeys.validToken(USER_ID, HOUSEHOLD_ID, "MEMBER"),
                        "X-Household-Id", "99999999-9999-4999-8999-999999999999",
                        "X-Household-Role", "OWNER"));

        Map<String, JsonNode> headers = lowerCasedHeaders(echoed.path("headers"));
        assertThat(headers.get("x-household-id").toString()).contains(HOUSEHOLD_ID);
        assertThat(headers.get("x-household-role").toString()).contains("MEMBER");
    }

    @Test
    void refreshAnnotatesWithNewTokenClaims() throws Exception {
        // Verlopen OWNER-token; de refresh-stub antwoordt met een MEMBER-token
        // (actuele rol). De doorgevoerde request moet MEMBER zien, niet OWNER.
        String responseBody = client.get().uri("/recipes/whatever")
                .header("Authorization", "Bearer " + TestKeys.expiredToken(USER_ID, HOUSEHOLD_ID, "OWNER"))
                .header("X-Refresh-Token", "demoted-refresh")
                .exchange()
                .expectStatus().isOk()
                .expectHeader().valueEquals("X-Refresh-Token", "rotated-refresh")
                .expectBody(String.class)
                .returnResult().getResponseBody();
        Map<String, JsonNode> headers =
                lowerCasedHeaders(MAPPER.readTree(responseBody).path("headers"));
        assertThat(headers.get("x-household-id").toString()).contains(HOUSEHOLD_ID);
        assertThat(headers.get("x-household-role").toString()).contains("MEMBER");
    }

    // ── Foutpad zonder/geldige token ─────────────────────────────────

    @Test
    void missingTokenIs401Unauthenticated() {
        client.get().uri("/recipes/whatever")
                .exchange()
                .expectStatus().isUnauthorized()
                .expectBody()
                .jsonPath("$.code").isEqualTo("UNAUTHENTICATED")
                .jsonPath("$.message").isNotEmpty();
    }

    @Test
    void malformedTokenIs401Unauthenticated() {
        client.get().uri("/recipes/whatever")
                .header("Authorization", "Bearer niet-geen-jwt")
                .exchange()
                .expectStatus().isUnauthorized()
                .expectBody()
                .jsonPath("$.code").isEqualTo("UNAUTHENTICATED");
    }

    @Test
    void wrongIssuerIs401Unauthenticated() {
        client.get().uri("/recipes/whatever")
                .header("Authorization", "Bearer " + TestKeys.wrongIssuerToken(USER_ID, HOUSEHOLD_ID, "OWNER"))
                .exchange()
                .expectStatus().isUnauthorized()
                .expectBody()
                .jsonPath("$.code").isEqualTo("UNAUTHENTICATED");
    }

    // ── Publieke routes ──────────────────────────────────────────────

    @Test
    void publicRoutesAreForwardedWithoutToken() throws Exception {
        // Alle publieke routes gaan door zonder token (API.md §3 v0.1.4:
        // ook de twee wachtwoord-reset-endpoints).
        Map<String, Map<String, Object>> routes = new HashMap<>();
        routes.put("/auth/login", Map.of("email", "x@y.be", "password", "w"));
        routes.put("/auth/password-reset/request", Map.of("email", "x@y.be"));
        routes.put("/auth/password-reset/confirm",
                Map.of("token", "t", "newPassword", "wachtwoord123"));
        // API.md §3 v0.1.8: de 6-cijferige code + e-mailadres zijn de machtiging (publiek).
        routes.put("/auth/password-reset/verify-code", Map.of("email", "x@y.be", "code", "123456"));
        // API.md §3 v0.1.13: e-mail-wijziging via verificatie — de publieke
        // bevestigingsroutes (de aanvraag /auth/me/email-change blijft auth'd).
        routes.put("/auth/email-change/confirm", Map.of("token", "t"));
        routes.put("/auth/email-change/verify-code", Map.of("newEmail", "x@y.be", "code", "123456"));
        for (Map.Entry<String, Map<String, Object>> route : routes.entrySet()) {
            JsonNode echoed = post(route.getKey(), route.getValue());
            assertThat(echoed).isNotNull();
            // Er mag geen Authorization meegekomen zijn van de client (die er géén stuurde).
            assertThat(lowerCasedHeaders(echoed.path("headers")).containsKey("authorization")).isFalse();
        }
    }

    @Test
    void resetTokenStatusIsPublicWithoutToken() throws Exception {
        // API.md §3 v0.1.5: GET /auth/password-reset/{token}/status is publiek
        // (de token zelf is de machtiging; de statuscheck lekt niets extra's —
        // de confirm zou dezelfde codes geven).
        JsonNode echoed = get("/auth/password-reset/someToken123/status", Map.of());
        assertThat(echoed).isNotNull();
        assertThat(lowerCasedHeaders(echoed.path("headers")).containsKey("authorization")).isFalse();
    }

    @Test
    void otherResetPathsStayProtected() {
        // Alleen /{token}/status is publiek: andere GET-paden onder
        // /auth/password-reset/ vereisen nog steeds een sessie.
        client.get().uri("/auth/password-reset/someToken123")
                .exchange()
                .expectStatus().isUnauthorized()
                .expectBody()
                .jsonPath("$.code").isEqualTo("UNAUTHENTICATED");
    }

    @Test
    void emailChangeStatusIsPublicWithoutToken() throws Exception {
        // API.md §3 v0.1.13: GET /auth/email-change/{token}/status is publiek
        // (zelfde machtigingspatroon als de reset-status).
        JsonNode echoed = get("/auth/email-change/someToken123/status", Map.of());
        assertThat(echoed).isNotNull();
        assertThat(lowerCasedHeaders(echoed.path("headers")).containsKey("authorization")).isFalse();
    }

    @Test
    void emailChangeRequestStaysProtected() {
        // POST /auth/me/email-change is auth'd (userId = X-User-Id uit de
        // gateway): zonder token blijft het 401.
        client.post().uri("/auth/me/email-change")
                .header("Content-Type", "application/json")
                .bodyValue(Map.of("newEmail", "x@y.be"))
                .exchange()
                .expectStatus().isUnauthorized()
                .expectBody()
                .jsonPath("$.code").isEqualTo("UNAUTHENTICATED");
    }

    @Test
    void publicRefreshEndpointIsNotReachable() {
        // API.md §2.2.3: POST /auth/refresh is alleen intern (auth-service) bereikbaar.
        client.post().uri("/auth/refresh")
                .header("Content-Type", "application/json")
                .bodyValue(Map.of("userId", USER_ID, "householdId", HOUSEHOLD_ID, "refreshToken", "x"))
                .exchange()
                .expectStatus().isNotFound()
                .expectBody()
                .jsonPath("$.code").isEqualTo("RESOURCE_NOT_FOUND");
    }

    // ── Transparent refresh (API.md §2.2, stap 2) ────────────────────

    @Test
    void expiredTokenTriggersInternalRefreshAndReturnsNewTokens() {
        client.get().uri("/recipes/whatever")
                .header("Authorization", "Bearer " + TestKeys.expiredToken(USER_ID, HOUSEHOLD_ID, "OWNER"))
                .header("X-Refresh-Token", "good-refresh")
                .exchange()
                .expectStatus().isOk()
                .expectHeader().value("X-Access-Token", value ->
                        assertThat(value).isNotBlank().isNotEqualTo(TestKeys.expiredToken(USER_ID, HOUSEHOLD_ID, "OWNER")))
                .expectHeader().valueEquals("X-Refresh-Token", "rotated-refresh")
                .expectBody();

        // De refresh-call bevatte de claims van het verlopen token + de refresh-token.
        String refreshBody = LAST_REFRESH_BODY.get();
        assertThat(refreshBody).isNotNull();
        assertThat(refreshBody).contains(USER_ID).contains(HOUSEHOLD_ID).contains("good-refresh");
    }

    @Test
    void refreshFailureIsPassedThroughWithAuthErrorCode() {
        client.get().uri("/recipes/whatever")
                .header("Authorization", "Bearer " + TestKeys.expiredToken(USER_ID, HOUSEHOLD_ID, "OWNER"))
                .header("X-Refresh-Token", "reused-refresh")
                .exchange()
                .expectStatus().isUnauthorized()
                .expectBody()
                .jsonPath("$.code").isEqualTo("SESSION_COMPROMISED")
                .jsonPath("$.message").isNotEmpty();
    }

    @Test
    void expiredSetupTokenRefreshesWithNullHouseholdId() {
        // Setup-sessie: verlopen token + refresh → de interne refresh-call moet
        // householdId=null meesturen (API.md §2.1 v0.1.3). De stub antwoordt
        // SESSION_EXPIRED (geen "good-refresh"), maar we controleren het body.
        client.get().uri("/auth/households")
                .header("Authorization", "Bearer " + TestKeys.expiredSetupToken(USER_ID))
                .header("X-Refresh-Token", "setup-refresh")
                .exchange()
                .expectStatus().isUnauthorized();

        String refreshBody = LAST_REFRESH_BODY.get();
        assertThat(refreshBody).isNotNull();
        assertThat(refreshBody).contains(USER_ID).contains("setup-refresh");
        assertThat(refreshBody).contains("\"householdId\":null");
    }

    @Test
    void expiredTokenWithoutRefreshHeaderIs401SessionExpired() {
        client.get().uri("/recipes/whatever")
                .header("Authorization", "Bearer " + TestKeys.expiredToken(USER_ID, HOUSEHOLD_ID, "OWNER"))
                .exchange()
                .expectStatus().isUnauthorized()
                .expectBody()
                .jsonPath("$.code").isEqualTo("SESSION_EXPIRED");
    }

    @Test
    void expiredTokenWithUnusableRefreshIs401FromAuthService() {
        client.get().uri("/recipes/whatever")
                .header("Authorization", "Bearer " + TestKeys.expiredToken(USER_ID, HOUSEHOLD_ID, "OWNER"))
                .header("X-Refresh-Token", "oud-rotated-refresh")
                .exchange()
                .expectStatus().isUnauthorized()
                .expectBody()
                .jsonPath("$.code").isEqualTo("SESSION_EXPIRED");
    }

    // ── Helpers ──────────────────────────────────────────────────────

    private JsonNode post(String path, Map<String, Object> body) throws Exception {
        String responseBody = client.post().uri(path)
                .header("Content-Type", "application/json")
                .bodyValue(body)
                .exchange()
                .expectStatus().isOk()
                .expectBody(String.class)
                .returnResult().getResponseBody();
        return MAPPER.readTree(responseBody);
    }

    private JsonNode get(String path, Map<String, String> headers) throws Exception {
        var spec = client.get().uri(path);
        headers.forEach(spec::header);
        String body = spec.exchange()
                .expectStatus().isOk()
                .expectBody(String.class)
                .returnResult().getResponseBody();
        return MAPPER.readTree(body);
    }

    /** Header-namen normaliseren naar lowercase voor case-insensitieve checks. */
    private static Map<String, JsonNode> lowerCasedHeaders(JsonNode headers) {
        Map<String, JsonNode> result = new HashMap<>();
        // Jackson 3: `properties()` retourneert een Iterable van entries (geén `fieldNames()`).
        for (Map.Entry<String, JsonNode> e : headers.properties()) {
            result.put(e.getKey().toLowerCase(), e.getValue());
        }
        return result;
    }
}
