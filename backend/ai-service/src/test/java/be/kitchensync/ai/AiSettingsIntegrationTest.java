package be.kitchensync.ai;

import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.web.client.RestTemplate;
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;

import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ConcurrentMap;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Integratie-tests (API.md §8, v0.1.21): echte Postgres (Testcontainers)
 * + een lokale fake OpenAI-provider. Deckt het volledige contract af:
 * rolregels (OWNER beheert, elk lid leest), keyPreview (nooit de ruwe
 * key), de model-proxy met Bearer-header, cascade-delete en het
 * foutformaat {code, message} (§1.1).
 *
 * <p>De tenant-headers ({@code X-User-Id}, {@code X-Household-Id},
 * {@code X-Household-Role}) worden hier handmatig meegegeven — in
 * productie zet de gateway ze uit het JWT (API.md §2.2).
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@Testcontainers
class AiSettingsIntegrationTest {

    private static final String MASTER_KEY =
            "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";

    @Container
    static final PostgreSQLContainer<?> POSTGRES = newPostgres("aidb");

    private static PostgreSQLContainer<?> newPostgres(String db) {
        PostgreSQLContainer<?> c = new PostgreSQLContainer<>("postgres:16");
        c.withDatabaseName(db);
        return c;
    }

    @DynamicPropertySource
    static void overrideProps(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", POSTGRES::getJdbcUrl);
        registry.add("spring.datasource.username", POSTGRES::getUsername);
        registry.add("spring.datasource.password", POSTGRES::getPassword);
        registry.add("ai.encryption-key", () -> MASTER_KEY);
    }

    private static HttpServer provider;
    private static int providerPort;
    static final ConcurrentMap<String, String> PROVIDER_HEADERS = new ConcurrentHashMap<>();

    @LocalServerPort
    int port;

    RestTemplate rest;

    @BeforeAll
    static void startFakeProvider() throws IOException {
        provider = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        provider.createContext("/models", exchange -> {
            PROVIDER_HEADERS.clear();
            for (var e : exchange.getRequestHeaders().entrySet()) {
                PROVIDER_HEADERS.put(e.getKey().toLowerCase(), e.getValue().get(0));
            }
            String body = """
                    {"object":"list","data":[
                      {"id":"gpt-4o","owned_by":"openai"},
                      {"id":"gpt-4o-mini","owned_by":"openai"}
                    ]}
                    """;
            byte[] out = body.getBytes(StandardCharsets.UTF_8);
            exchange.getResponseHeaders().add("Content-Type", "application/json");
            exchange.sendResponseHeaders(200, out.length);
            try (OutputStream os = exchange.getResponseBody()) {
                os.write(out);
            }
        });
        provider.start();
        providerPort = provider.getAddress().getPort();
    }

    @BeforeEach
    void setUp() {
        // RestTemplate zonder fout-throwen: we claimen zelf de statuscodes.
        rest = new RestTemplate(new org.springframework.http.client.HttpComponentsClientHttpRequestFactory());
        rest.setErrorHandler(response -> false);
    }

    private HttpHeaders headers(String userId, String householdId, String role) {
        HttpHeaders h = new HttpHeaders();
        h.add("X-User-Id", userId);
        h.add("X-Household-Id", householdId);
        h.add("X-Household-Role", role);
        return h;
    }

    private ResponseEntity<String> call(HttpMethod method, String path,
                                        String userId, String householdId, String role,
                                        Object body) {
        HttpHeaders h = headers(userId, householdId, role);
        if (body instanceof String) {
            h.setContentType(MediaType.APPLICATION_JSON);
        }
        return rest.exchange("http://localhost:" + port + path, method,
                new HttpEntity<>(body, h), String.class);
    }

    private Map<String, Object> json(String body) {
        return new tools.jackson.databind.json.JsonMapper()
                .readValue(body, new tools.jackson.core.type.TypeReference<Map<String, Object>>() {
                });
    }

    private List<Object> jsonList(String body) {
        return new tools.jackson.databind.json.JsonMapper()
                .readValue(body, new tools.jackson.core.type.TypeReference<List<Object>>() {
                });
    }

    // ── GET /ai/settings ───────────────────────────────────────────────

    @Test
    void settingsUnconfiguredForNewHousehold() {
        ResponseEntity<String> res = call(HttpMethod.GET, "/ai/settings", "u-1", "hh-new", "OWNER", null);

        assertThat(res.getStatusCode().value()).isEqualTo(200);
        Map<String, Object> body = json(res.getBody());
        assertThat(body.get("configured")).isEqualTo(false);
        assertThat(body.get("baseUrl")).isNull();
    }

    // ── PUT /ai/settings (OWNER) ───────────────────────────────────────

    @Test
    void ownerCanSaveConfigurationAndSeesKeyPreview() {
        String body = """
                {"baseUrl":"http://127.0.0.1:%d","apiKey":"sk-abcdef1234","model":"gpt-4o"}
                """.formatted(providerPort);

        ResponseEntity<String> res = call(HttpMethod.PUT, "/ai/settings", "u-owner", "hh-1", "OWNER", body);

        assertThat(res.getStatusCode().value()).isEqualTo(200);
        Map<String, Object> view = json(res.getBody());
        assertThat(view.get("configured")).isEqualTo(true);
        assertThat(view.get("baseUrl")).isEqualTo("http://127.0.0.1:" + providerPort);
        assertThat(view.get("model")).isEqualTo("gpt-4o");
        assertThat(view.get("keyPreview")).isEqualTo("••••1234");
        // De ruwe key mag in géén response verschijnen:
        assertThat(res.getBody()).doesNotContain("sk-abcdef1234");
    }

    @Test
    void memberCannotSaveConfiguration() {
        String body = """
                {"baseUrl":"http://127.0.0.1:%d","apiKey":"sk-hacker","model":"gpt-4o"}
                """.formatted(providerPort);

        ResponseEntity<String> res = call(HttpMethod.PUT, "/ai/settings", "u-member", "hh-1", "MEMBER", body);

        assertThat(res.getStatusCode().value()).isEqualTo(403);
        Map<String, Object> err = json(res.getBody());
        assertThat(err.get("code")).isEqualTo("FORBIDDEN");
    }

    @Test
    void saveWithoutSchemeIsValidationError() {
        ResponseEntity<String> res = call(HttpMethod.PUT, "/ai/settings", "u-owner", "hh-1", "OWNER",
                "{\"baseUrl\":\"api.openai.com/v1\",\"apiKey\":\"sk-1\"}");

        assertThat(res.getStatusCode().value()).isEqualTo(400);
        Map<String, Object> err = json(res.getBody());
        assertThat(err.get("code")).isEqualTo("VALIDATION_ERROR");
    }

    @Test
    void memberCanReadConfiguration() {
        call(HttpMethod.PUT, "/ai/settings", "u-owner", "hh-1", "OWNER",
                "{\"baseUrl\":\"http://127.0.0.1:" + providerPort + "\",\"apiKey\":\"sk-abcdef1234\"}");

        ResponseEntity<String> res = call(HttpMethod.GET, "/ai/settings", "u-member", "hh-1", "MEMBER", null);

        assertThat(res.getStatusCode().value()).isEqualTo(200);
        Map<String, Object> view = json(res.getBody());
        assertThat(view.get("configured")).isEqualTo(true);
        assertThat(view.get("keyPreview")).isEqualTo("••••1234");
        assertThat(res.getBody()).doesNotContain("sk-abcdef1234");
    }

    // ── GET /ai/models (elk lid) ───────────────────────────────────────

    @Test
    void modelsForUnconfiguredHouseholdIsConfigMissing() {
        ResponseEntity<String> res = call(HttpMethod.GET, "/ai/models", "u-1", "hh-new", "MEMBER", null);

        assertThat(res.getStatusCode().value()).isEqualTo(400);
        Map<String, Object> err = json(res.getBody());
        assertThat(err.get("code")).isEqualTo("LLM_CONFIG_MISSING");
    }

    @Test
    @SuppressWarnings("unchecked")
    void modelsUsesTheStoredKeyAsBearerToken() {
        call(HttpMethod.PUT, "/ai/settings", "u-owner", "hh-1", "OWNER",
                "{\"baseUrl\":\"http://127.0.0.1:" + providerPort + "\",\"apiKey\":\"sk-abcdef1234\"}");

        ResponseEntity<String> res = call(HttpMethod.GET, "/ai/models", "u-member", "hh-1", "MEMBER", null);

        assertThat(res.getStatusCode().value()).isEqualTo(200);
        List<Object> models = jsonList(res.getBody());
        assertThat(models).hasSize(2);
        assertThat((Map<String, Object>) models.get(0)).containsEntry("id", "gpt-4o");
        // De opgeslagen key is de Bearer-token naar de provider:
        assertThat(PROVIDER_HEADERS.get("authorization")).isEqualTo("Bearer sk-abcdef1234");
    }

    @Test
    void providerFailureIsUpstreamErrorWithoutKeyLeak() {
        // Huishouden wijst naar een dode poort → onbereikbare provider.
        call(HttpMethod.PUT, "/ai/settings", "u-owner", "hh-1", "OWNER",
                "{\"baseUrl\":\"http://127.0.0.1:1\",\"apiKey\":\"sk-abcdef1234\"}");

        ResponseEntity<String> res = call(HttpMethod.GET, "/ai/models", "u-member", "hh-1", "MEMBER", null);

        assertThat(res.getStatusCode().value()).isEqualTo(502);
        Map<String, Object> err = json(res.getBody());
        assertThat(err.get("code")).isEqualTo("LLM_UPSTREAM_ERROR");
        assertThat(err.get("message").toString()).doesNotContain("sk-abcdef1234");
    }

    // ── DELETE /ai/settings (OWNER) ───────────────────────────────────

    @Test
    void ownerCanDeleteConfiguration() {
        call(HttpMethod.PUT, "/ai/settings", "u-owner", "hh-1", "OWNER",
                "{\"baseUrl\":\"http://127.0.0.1:" + providerPort + "\",\"apiKey\":\"sk-abcdef1234\"}");

        ResponseEntity<String> del = call(HttpMethod.DELETE, "/ai/settings", "u-owner", "hh-1", "OWNER", null);

        assertThat(del.getStatusCode().value()).isEqualTo(204);
        ResponseEntity<String> after = call(HttpMethod.GET, "/ai/settings", "u-owner", "hh-1", "OWNER", null);
        assertThat(json(after.getBody()).get("configured")).isEqualTo(false);
    }

    @Test
    void memberCannotDeleteConfiguration() {
        ResponseEntity<String> res = call(HttpMethod.DELETE, "/ai/settings", "u-member", "hh-1", "MEMBER", null);

        assertThat(res.getStatusCode().value()).isEqualTo(403);
    }

    // ── cascade (auth-service) ─────────────────────────────────────────

    @Test
    void internalHouseholdDeleteClearsConfiguration() {
        call(HttpMethod.PUT, "/ai/settings", "u-owner", "hh-1", "OWNER",
                "{\"baseUrl\":\"http://127.0.0.1:" + providerPort + "\",\"apiKey\":\"sk-abcdef1234\"}");

        ResponseEntity<String> del = call(HttpMethod.DELETE,
                "/internal/households/hh-1", "u-system", "hh-1", "MEMBER", null);

        assertThat(del.getStatusCode().value()).isEqualTo(204);
        ResponseEntity<String> after = call(HttpMethod.GET, "/ai/settings", "u-owner", "hh-1", "OWNER", null);
        assertThat(json(after.getBody()).get("configured")).isEqualTo(false);
    }

    // ── ontsluiting via de gateway (API.md §2.2) ──────────────────────

    @Test
    void missingHouseholdHeaderIsUnauthorized() {
        HttpHeaders h = new HttpHeaders();
        h.add("X-User-Id", "u-1");
        // X-Household-Id ontbreekt — in productie onmogelijk via de
        // gateway (die zet hem alleen uit een geldige access token).
        ResponseEntity<String> res = rest.exchange(
                "http://localhost:" + port + "/ai/settings", HttpMethod.GET,
                new HttpEntity<>(h), String.class);

        assertThat(res.getStatusCode().value()).isEqualTo(401);
        Map<String, Object> err = json(res.getBody());
        assertThat(err.get("code")).isEqualTo("UNAUTHENTICATED");
    }
}
