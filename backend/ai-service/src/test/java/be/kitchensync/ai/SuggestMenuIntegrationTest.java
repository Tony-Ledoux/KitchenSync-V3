package be.kitchensync.ai;

import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.AfterAll;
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
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Integratie-tests voor {@code POST /ai/suggest-menu}
 * (API.md §8, v0.1.33): echte Postgres (Testcontainers) + twee fake
 * HTTP-servers (LLM-provider, planning-service). Deckt:
 * <ul>
 *   <li>happy-path: de LLM kiest uit de veilige lijsten →
 *       {@code WeekMenuProposal}-vorm met per-dag {@code reason},
 *       Bearer-key + tenant-headers doorgegeven aan de planning-service;</li>
 *   <li>server-side validatie: hallucineerde recipeId óf vergeten dag →
 *       <b>fallback</b> op de best beoordeelde optie van die dag;</li>
 *   <li>dessert alleen op een verjaardagsdag (op een andere dag → {@code null});</li>
 *   <li>LLM_CONFIG_MISSING, CONTEXT_UNAVAILABLE (planning down),
 *       LLM_RESPONSE_INVALID (ongejson) en het foutformaat (§1.1);</li>
 *   <li>cancel van een onbekende request → 404 (tenant-lek vermeden).</li>
 * </ul>
 *
 * <p>Tenant-headers worden handmatig meegegeven (de gateway zet ze in
 * productie uit het JWT, API.md §2.2).
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@Testcontainers
class SuggestMenuIntegrationTest {

    private static final String MASTER_KEY =
            "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";

    @Container
    static final PostgreSQLContainer<?> POSTGRES = new PostgreSQLContainer<>("postgres:16");

    static {
        POSTGRES.withDatabaseName("aimenudb");
    }

    @DynamicPropertySource
    static void overrideProps(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", POSTGRES::getJdbcUrl);
        registry.add("spring.datasource.username", POSTGRES::getUsername);
        registry.add("spring.datasource.password", POSTGRES::getPassword);
        registry.add("ai.encryption-key", () -> MASTER_KEY);
        registry.add("ai.recipe-base-url", () -> "http://127.0.0.1:" + recipePort);
        registry.add("ai.auth-base-url", () -> "http://127.0.0.1:" + authPort);
        registry.add("ai.planning-base-url", () -> "http://127.0.0.1:" + planningPort);
    }

    // ── Fake-servers ────────────────────────────────────────────────────

    private static HttpServer provider, planning;
    private static int providerPort, planningPort, recipePort, authPort;
    static final ConcurrentMap<String, String> PROVIDER_HEADERS = new ConcurrentHashMap<>();
    static final ConcurrentMap<String, String> PLANNING_HEADERS = new ConcurrentHashMap<>();

    /** Wat de "provider" als weekmenu-antwoord teruggeeft (per test instelbaar). */
    static final AtomicReference<String> PROVIDER_MENU = new AtomicReference<>(null);
    /** Testvlag: de planning-service faalt. */
    static final AtomicBoolean PLANNING_DOWN = new AtomicBoolean(false);

    /** 7 dagen, elk met een veilige main-lijst; 2026-06-10 = verjaardag + dessert. */
    private static String internalMenu() {
        StringBuilder days = new StringBuilder();
        String[] dates = {"2026-06-08", "2026-06-09", "2026-06-10", "2026-06-11",
                "2026-06-12", "2026-06-13", "2026-06-14"};
        for (int i = 0; i < dates.length; i++) {
            boolean birthday = dates[i].equals("2026-06-10");
            String birthdayField = birthday ? "[\"u-1\"]" : "[]";
            String dessertField = birthday
                    ? "[{\"recipeId\":\"r-taart\",\"name\":\"Taart\",\"score\":4.0,\"warnings\":[]}]"
                    : "[]";
            if (i > 0) {
                days.append(",");
            }
            days.append("{\"date\":\"").append(dates[i]).append("\",")
                    .append("\"birthday\":").append(birthdayField).append(",")
                    .append("\"birthdayAbsent\":false,")
                    .append("\"present\":[\"u-1\",\"u-2\"],\"absent\":[],")
                    .append("\"main\":[")
                    .append("{\"recipeId\":\"r-kip\",\"name\":\"Kip\",\"score\":5.0,\"warnings\":[]},")
                    .append("{\"recipeId\":\"r-veggie\",\"name\":\"Veggie\",\"score\":3.0,\"warnings\":[]}")
                    .append("],")
                    .append("\"dessert\":").append(dessertField)
                    .append("}");
        }
        return "{\"from\":\"2026-06-08\",\"safeCount\":4,\"excludedCount\":2,\"days\":["
                + days + "]}";
    }

    static final String DEFAULT_MENU = """
            {
              "days": [
                {"date":"2026-06-08","main":"r-kip","dessert":null,"reason":"Begin van de week."},
                {"date":"2026-06-09","main":"r-veggie","dessert":null,"reason":"Variatie."},
                {"date":"2026-06-10","main":"r-kip","dessert":"r-taart","reason":"Verjaardag — de jarige houdt van kip."},
                {"date":"2026-06-11","main":"r-kip","dessert":null,"reason":"Vlot."},
                {"date":"2026-06-12","main":"r-veggie","dessert":null,"reason":"Zichtbaar."},
                {"date":"2026-06-13","main":"r-kip","dessert":null,"reason":"Afwisseling."},
                {"date":"2026-06-14","main":"r-kip","dessert":null,"reason":"Einde week."}
              ]
            }
            """;

    @BeforeAll
    static void startFakes() throws IOException {
        // 1) LLM-provider: POST /chat/completions
        provider = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        provider.createContext("/chat/completions", exchange -> {
            PROVIDER_HEADERS.clear();
            for (var e : exchange.getRequestHeaders().entrySet()) {
                PROVIDER_HEADERS.put(e.getKey().toLowerCase(), e.getValue().get(0));
            }
            exchange.getRequestBody().readAllBytes(); // aflezen
            String content = PROVIDER_MENU.get();
            String body = "{\"choices\":[{\"message\":{\"role\":\"assistant\",\"content\":"
                    + new tools.jackson.databind.json.JsonMapper().writeValueAsString(content) + "}}]}";
            byte[] out = body.getBytes(StandardCharsets.UTF_8);
            exchange.getResponseHeaders().add("Content-Type", "application/json");
            exchange.sendResponseHeaders(200, out.length);
            try (OutputStream os = exchange.getResponseBody()) {
                os.write(out);
            }
        });
        provider.start();
        providerPort = provider.getAddress().getPort();

        // 2) planning-service: POST /internal/week-menu (de veilige basis)
        planning = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        planning.createContext("/internal/week-menu", exchange -> {
            if (PLANNING_DOWN.get()) {
                exchange.sendResponseHeaders(503, -1);
                exchange.close();
                return;
            }
            PLANNING_HEADERS.clear();
            for (var e : exchange.getRequestHeaders().entrySet()) {
                PLANNING_HEADERS.put(e.getKey().toLowerCase(), e.getValue().get(0));
            }
            exchange.getRequestBody().readAllBytes(); // aflezen
            reply(exchange, internalMenu());
        });
        planning.start();
        planningPort = planning.getAddress().getPort();

        // 3) recipe/auth: niet gebruikt door suggest-menu (alleen ContextClient
        //    voor generate-recipe) — de DynamicPropertySource verwijst naar
        //    dummy-poorten zodat de beans wel kunnen worden geconstrueerd.
        recipePort = freePort();
        authPort = freePort();
    }

    static int freePort() {
        try (java.net.ServerSocket s = new java.net.ServerSocket(0)) {
            return s.getLocalPort();
        } catch (IOException e) {
            throw new IllegalStateException(e);
        }
    }

    @AfterAll
    static void stopFakes() {
        provider.stop(0);
        planning.stop(0);
    }

    static void reply(com.sun.net.httpserver.HttpExchange exchange, String body) throws IOException {
        byte[] out = body.getBytes(StandardCharsets.UTF_8);
        exchange.getResponseHeaders().add("Content-Type", "application/json");
        exchange.sendResponseHeaders(200, out.length);
        try (OutputStream os = exchange.getResponseBody()) {
            os.write(out);
        }
    }

    // ── Test-setup ──────────────────────────────────────────────────────

    @LocalServerPort
    int port;

    RestTemplate rest;

    @BeforeEach
    void setUp() {
        rest = new RestTemplate(new org.springframework.http.client.HttpComponentsClientHttpRequestFactory());
        rest.setErrorHandler(response -> false);
        PROVIDER_MENU.set(DEFAULT_MENU);
        PLANNING_DOWN.set(false);
    }

    private HttpHeaders headers(String userId, String householdId) {
        HttpHeaders h = new HttpHeaders();
        h.add("X-User-Id", userId);
        h.add("X-Household-Id", householdId);
        return h;
    }

    private ResponseEntity<String> call(HttpMethod method, String path,
                                        String userId, String householdId, Object body) {
        HttpHeaders h = headers(userId, householdId);
        if (body instanceof String) {
            h.setContentType(MediaType.APPLICATION_JSON);
        }
        return rest.exchange("http://localhost:" + port + path, method,
                new HttpEntity<>(body, h), String.class);
    }

    @SuppressWarnings("unchecked")
    private Map<String, Object> json(String body) {
        return new tools.jackson.databind.json.JsonMapper()
                .readValue(body, new tools.jackson.core.type.TypeReference<Map<String, Object>>() {
                });
    }

    private void configureHousehold(String householdId) {
        String body = """
                {"baseUrl":"http://127.0.0.1:%d","apiKey":"sk-testkey12345678","model":"gpt-4o"}
                """.formatted(providerPort);
        HttpHeaders h = headers("u-owner", householdId);
        h.add("X-Household-Role", "OWNER");
        h.setContentType(MediaType.APPLICATION_JSON);
        ResponseEntity<String> res = rest.exchange("http://localhost:" + port + "/ai/settings",
                HttpMethod.PUT, new HttpEntity<>(body, h), String.class);
        assertThat(res.getStatusCode().value()).as(res.getBody()).isEqualTo(200);
    }

    // ── Tests ───────────────────────────────────────────────────────────

    @Test
    void suggestReturnsValidatedProposalAndForwardsTenantHeaders() {
        configureHousehold("hh-menu");

        ResponseEntity<String> res = call(HttpMethod.POST, "/ai/suggest-menu",
                "u-2", "hh-menu", "{}");

        assertThat(res.getStatusCode().value()).as(res.getBody()).isEqualTo(200);
        Map<String, Object> p = json(res.getBody());
        assertThat(p.get("from")).isEqualTo("2026-06-08");
        assertThat(p.get("safeCount")).isEqualTo(4);
        assertThat(p.get("excludedCount")).isEqualTo(2);
        List<Map<String, Object>> days = (List<Map<String, Object>>) p.get("days");
        assertThat(days).hasSize(7);

        // Dag 0: LLM koos r-kip (in de veilige lijst) + reason meegegeven.
        Map<String, Object> d0 = days.get(0);
        assertThat(((Map<String, Object>) d0.get("main")).get("recipeId")).isEqualTo("r-kip");
        assertThat(d0.get("reason")).isEqualTo("Begin van de week.");
        assertThat(d0.get("dessert")).isNull();

        // Verjaardagsdag (2026-06-10): dessert WÉL gekozen (r-taart).
        Map<String, Object> d2 = days.get(2);
        assertThat((List<String>) d2.get("birthday")).contains("u-1");
        assertThat(((Map<String, Object>) d2.get("dessert")).get("recipeId")).isEqualTo("r-taart");

        // Geen ruwe key in de response:
        assertThat(res.getBody()).doesNotContain("sk-testkey12345678");

        // Provider-claim: Bearer-key. Tenant-claim: de planning-service ontving
        // de tenant-headers (doorgegeven, AGENTS.md).
        assertThat(PROVIDER_HEADERS.get("authorization")).isEqualTo("Bearer sk-testkey12345678");
        assertThat(PLANNING_HEADERS.get("x-user-id")).isEqualTo("u-2");
        assertThat(PLANNING_HEADERS.get("x-household-id")).isEqualTo("hh-menu");
    }

    @Test
    void hallucinatedRecipeFallsBackToBestRated() {
        configureHousehold("hh-halluc");
        // De "provider" stelt een recept voor dat NIET in de veilige lijst
        // staat (hallucinatie) → de server valt terug op de best beoordeelde
        // optie van die dag (r-kip, score 5.0 = list.get(0)).
        PROVIDER_MENU.set("""
                {"days":[{"date":"2026-06-08","main":"r-niet-veilig","dessert":null,"reason":"?"},
                         {"date":"2026-06-09","main":"r-niet-veilig","dessert":null,"reason":"?"},
                         {"date":"2026-06-10","main":"r-niet-veilig","dessert":null,"reason":"?"},
                         {"date":"2026-06-11","main":"r-niet-veilig","dessert":null,"reason":"?"},
                         {"date":"2026-06-12","main":"r-niet-veilig","dessert":null,"reason":"?"},
                         {"date":"2026-06-13","main":"r-niet-veilig","dessert":null,"reason":"?"},
                         {"date":"2026-06-14","main":"r-niet-veilig","dessert":null,"reason":"?"}]}
                """);

        ResponseEntity<String> res = call(HttpMethod.POST, "/ai/suggest-menu",
                "u-2", "hh-halluc", "{}");

        assertThat(res.getStatusCode().value()).as(res.getBody()).isEqualTo(200);
        List<Map<String, Object>> days =
                (List<Map<String, Object>>) json(res.getBody()).get("days");
        for (Map<String, Object> d : days) {
            assertThat(((Map<String, Object>) d.get("main")).get("recipeId"))
                    .as("dag " + d.get("date")).isEqualTo("r-kip");
        }
    }

    @Test
    void missingDayFallsBackToBestRated() {
        configureHousehold("hh-missing");
        // De "provider" vergeten dag 3 (2026-06-11) → die dag krijgt de
        // best beoordeelde optie (r-kip) en géén reason.
        PROVIDER_MENU.set("""
                {"days":[{"date":"2026-06-08","main":"r-kip","dessert":null,"reason":"ok"},
                         {"date":"2026-06-09","main":"r-veggie","dessert":null,"reason":"ok"},
                         {"date":"2026-06-10","main":"r-kip","dessert":"r-taart","reason":"ok"},
                         {"date":"2026-06-12","main":"r-kip","dessert":null,"reason":"ok"},
                         {"date":"2026-06-13","main":"r-kip","dessert":null,"reason":"ok"},
                         {"date":"2026-06-14","main":"r-kip","dessert":null,"reason":"ok"}]}
                """);

        ResponseEntity<String> res = call(HttpMethod.POST, "/ai/suggest-menu",
                "u-2", "hh-missing", "{}");

        assertThat(res.getStatusCode().value()).as(res.getBody()).isEqualTo(200);
        List<Map<String, Object>> days =
                (List<Map<String, Object>>) json(res.getBody()).get("days");
        assertThat(days).hasSize(7); // alle 7 dagen aanwezig
        Map<String, Object> d3 = days.get(3); // 2026-06-11
        assertThat(d3.get("date")).isEqualTo("2026-06-11");
        assertThat(((Map<String, Object>) d3.get("main")).get("recipeId")).isEqualTo("r-kip");
        assertThat(d3.get("reason")).isNull(); // vergeten → géén LLM-reason
    }

    @Test
    void dessertOnlyOnBirthdayDay() {
        configureHousehold("hh-dessert");
        // De "provider" stelt op een NIET-verjaardagsdag een dessert voor —
        // de server mag die níét toelaten (dessert alleen op een verjaardag).
        PROVIDER_MENU.set("""
                {"days":[{"date":"2026-06-08","main":"r-kip","dessert":"r-taart","reason":"?"}]}
                """);

        ResponseEntity<String> res = call(HttpMethod.POST, "/ai/suggest-menu",
                "u-2", "hh-dessert", "{}");

        assertThat(res.getStatusCode().value()).as(res.getBody()).isEqualTo(200);
        List<Map<String, Object>> days =
                (List<Map<String, Object>>) json(res.getBody()).get("days");
        // Dag 0 (2026-06-08) is géén verjaardag → dessert is null.
        assertThat(days.get(0).get("dessert")).isNull();
        // En de verjaardagsdag (index 2, 2026-06-10) mag wél een dessert hebben
        // (hier vergeten door de LLM → fallback: best beoordeelde dessert = r-taart).
        assertThat(((Map<String, Object>) days.get(2).get("dessert")).get("recipeId")).isEqualTo("r-taart");
    }

    @Test
    void unconfiguredHouseholdGetsConfigMissing() {
        ResponseEntity<String> res = call(HttpMethod.POST, "/ai/suggest-menu",
                "u-1", "hh-never-configured", "{}");

        assertThat(res.getStatusCode().value()).isEqualTo(400);
        Map<String, Object> err = json(res.getBody());
        assertThat(err.get("code")).isEqualTo("LLM_CONFIG_MISSING");
    }

    @Test
    void planningOutageIsContextUnavailable() {
        configureHousehold("hh-outage");
        PLANNING_DOWN.set(true); // zusterservice faalt

        ResponseEntity<String> res = call(HttpMethod.POST, "/ai/suggest-menu",
                "u-2", "hh-outage", "{}");

        assertThat(res.getStatusCode().value()).isEqualTo(502);
        Map<String, Object> err = json(res.getBody());
        assertThat(err.get("code")).isEqualTo("CONTEXT_UNAVAILABLE");
    }

    @Test
    void malformedProviderAnswerIsInvalidResponse() {
        configureHousehold("hh-malformed");
        PROVIDER_MENU.set("Dit is geen JSON, sorry.");

        ResponseEntity<String> res = call(HttpMethod.POST, "/ai/suggest-menu",
                "u-2", "hh-malformed", "{}");

        assertThat(res.getStatusCode().value()).isEqualTo(502);
        Map<String, Object> err = json(res.getBody());
        assertThat(err.get("code")).isEqualTo("LLM_RESPONSE_INVALID");
    }

    @Test
    void cancelUnknownRequestReturns404() {
        HttpHeaders h = headers("u-2", "hh-menu");
        h.add("X-Request-Id", java.util.UUID.randomUUID().toString());
        ResponseEntity<String> cancel = rest.exchange(
                "http://localhost:" + port + "/ai/suggest-menu/cancel",
                HttpMethod.POST, new HttpEntity<>(h), String.class);
        assertThat(cancel.getStatusCode().value()).as(String.valueOf(cancel.getBody())).isEqualTo(404);
        Map<String, Object> err = json(cancel.getBody());
        assertThat(err.get("code")).isEqualTo("NOT_FOUND");
    }
}
