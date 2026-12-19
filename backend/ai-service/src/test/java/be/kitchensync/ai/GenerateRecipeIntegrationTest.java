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
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ConcurrentMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Integratie-tests voor {@code POST /ai/generate-recipe}
 * (API.md §8, v0.1.26): echte Postgres (Testcontainers) + drie fake
 * HTTP-servers (LLM-provider, auth-service, recipe-service). Deckt:
 * het volledige happy-path (voorstel + Bearer-key + tenant-headers),
 * de allergenen-safety (te-voorkomend allergeen → 502, niets bewaard),
 * LLM_CONFIG_MISSING, CONTEXT_UNAVAILABLE en het foutformaat (§1.1).
 *
 * <p>Tenant-headers worden handmatig meegegeven (de gateway zet ze in
 * productie uit het JWT, API.md §2.2).
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@Testcontainers
class GenerateRecipeIntegrationTest {

    private static final String MASTER_KEY =
            "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    private static final String PRODUCT_ID = "11111111-1111-1111-1111-111111111111";
    private static final String CATEGORY_ID = "22222222-2222-2222-2222-222222222222";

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
        registry.add("ai.recipe-base-url", () -> "http://127.0.0.1:" + recipePort);
        registry.add("ai.auth-base-url", () -> "http://127.0.0.1:" + authPort);
    }

    // ── Fake-servers ────────────────────────────────────────────────────

    private static HttpServer provider, auth, recipe;
    private static int providerPort, authPort, recipePort;
    static final ConcurrentMap<String, String> PROVIDER_HEADERS = new ConcurrentHashMap<>();
    static final AtomicReference<String> LAST_PROVIDER_BODY = new AtomicReference<>();

    /** Wat de "provider" als recept-antwoord teruggeeft (per test instelbaar). */
    static final AtomicReference<String> PROVIDER_RECIPE = new AtomicReference<>("<default>");
    /** Testvlag: de dieet-profiel-opvraging (auth-service) faalt. */
    static final AtomicReference<Boolean> AUTH_DOWN = new AtomicReference<>(false);

    static final String DEFAULT_RECIPE = """
            {
              "name": "Kaasfondue met appel",
              "description": "Smerig en zoet.",
              "category": "hoofdgerechten",
              "portions": 2,
              "prepMinutes": 15,
              "cookMinutes": 20,
              "ingredients": [
                {"productId": "%s", "name": "kaas", "quantity": 200, "unit": "gram"},
                {"productId": null, "name": "witte wijn", "quantity": 150, "unit": "ml"}
              ],
              "steps": ["Ras de kaas.", "Verwarm de ketel.", "Serveer."],
              "newProducts": [
                {"name": "witte wijn", "unit": "ml",
                 "units": [{"name": "fles", "baseAmount": 750, "baseUnit": "ml"}],
                 "category": "pantry",
                 "allergens": [],
                 "storage": {"preferred": "KAST", "closed": {"KAST": "P1Y"}}}
              ]
            }
            """.formatted(PRODUCT_ID);

    @BeforeAll
    static void startFakes() throws IOException {
        // 1) LLM-provider: POST /chat/completions
        provider = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        provider.createContext("/chat/completions", exchange -> {
            PROVIDER_HEADERS.clear();
            for (var e : exchange.getRequestHeaders().entrySet()) {
                PROVIDER_HEADERS.put(e.getKey().toLowerCase(), e.getValue().get(0));
            }
            LAST_PROVIDER_BODY.set(new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8));
            String content = PROVIDER_RECIPE.get();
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

        // 2) auth-service: GET /auth/households/{id}/members (dieet-profielen)
        auth = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        auth.createContext("/auth/households/", exchange -> {
            if (AUTH_DOWN.get()) {
                exchange.sendResponseHeaders(503, -1);
                exchange.close();
                return;
            }
            if (exchange.getRequestMethod().equals("GET")
                    && exchange.getRequestURI().getPath().endsWith("/members")) {
                String body = """
                        {"members":[
                          {"userId":"u-1","email":"a@b.c","name":"A","role":"OWNER",
                           "allergens":["pinda"],"avoidProducts":["99999999-9999-9999-9999-999999999999"],
                           "addedAt":"2026-01-01T00:00:00Z"},
                          {"userId":"u-2","email":"b@b.c","name":"B","role":"MEMBER",
                           "allergens":[],"avoidProducts":[],"addedAt":"2026-01-02T00:00:00Z"}
                        ],
                         "children":[
                           {"childId":"c-1","name":"Kid","birthDate":"2020-01-01",
                            "allergens":["pinda"],"avoidProducts":[],"scheduleRef":null}
                        ]}
                        """;
                reply(exchange, body);
            } else {
                reply(exchange, "{}");
            }
        });
        auth.start();
        authPort = auth.getAddress().getPort();

        // 3) recipe-service: producten, recepten, categorieën, allergenen
        recipe = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        recipe.createContext("/recipes", exchange -> {
            String path = exchange.getRequestURI().getPath();
            String query = exchange.getRequestURI().getQuery();
            if (path.equals("/recipes/products")) {
                boolean household = query != null && query.contains("scope=household");
                String body = household
                        ? "{\"content\":[],\"totalElements\":0,\"totalPages\":0,\"page\":0,\"size\":100}"
                        : "{\"content\":["
                              + "{\"id\":\"" + PRODUCT_ID + "\",\"global\":true,\"name\":\"kaas\","
                              + "\"category\":\"" + CATEGORY_ID + "\",\"unit\":\"gram\","
                              + "\"units\":[],\"allergens\":[\"melk\"],\"photoRef\":null,\"storage\":null,\"deleted\":false},"
                              + "{\"id\":\"99999999-9999-9999-9999-999999999999\",\"global\":true,"
                              + "\"name\":\"pinda-moei\",\"category\":\"" + CATEGORY_ID + "\",\"unit\":\"gram\","
                              + "\"units\":[],\"allergens\":[\"pinda\"],\"photoRef\":null,\"storage\":null,\"deleted\":false}"
                              + "],\"totalElements\":2,\"totalPages\":1,\"page\":0,\"size\":100}";
                reply(exchange, body);
            } else if (path.equals("/recipes")) {
                reply(exchange, "{\"content\":["
                        + "{\"id\":\"r1\",\"name\":\"Kipstoofpot\"}],"
                        + "\"totalElements\":1,\"totalPages\":1,\"page\":0,\"size\":100}");
            } else if (path.equals("/recipes/product-categories")) {
                reply(exchange, "[{\"id\":\"" + CATEGORY_ID + "\",\"name\":\"Zuivel\"},"
                        + "{\"id\":\"55555555-5555-5555-5555-555555555555\",\"name\":\"Pantry\"}]");
            } else if (path.equals("/recipes/allergens")) {
                reply(exchange, "[{\"id\":\"melk\",\"name\":\"melk\",\"examples\":[\"kaas\"]},"
                        + "{\"id\":\"pinda\",\"name\":\"pinda\",\"examples\":[\"pindakaas\"]}]");
            } else {
                reply(exchange, "{}");
            }
        });
        recipe.start();
        recipePort = recipe.getAddress().getPort();
    }

    @AfterAll
    static void stopFakes() {
        provider.stop(0);
        auth.stop(0);
        recipe.stop(0);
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
        PROVIDER_RECIPE.set(DEFAULT_RECIPE);
        AUTH_DOWN.set(false);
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

    private void configureHousehold(String householdId) {
        String body = """
                {"baseUrl":"http://127.0.0.1:%d","apiKey":"sk-testkey12345678","model":"gpt-4o"}
                """.formatted(providerPort);
        ResponseEntity<String> res = call(HttpMethod.PUT, "/ai/settings",
                "u-owner", householdId, "OWNER", body);
        assertThat(res.getStatusCode().value()).as(res.getBody()).isEqualTo(200);
    }

    // ── Tests ───────────────────────────────────────────────────────────

    @Test
    void generateReturnsValidatedProposalAndSendsKeyAsBearer() {
        configureHousehold("hh-gen");

        ResponseEntity<String> res = call(HttpMethod.POST, "/ai/generate-recipe",
                "u-2", "hh-gen", "MEMBER",
                "{\"description\":\"vlot iets met kaas\",\"category\":\"hoofdgerechten\",\"portions\":2}");

        assertThat(res.getStatusCode().value()).as(res.getBody()).isEqualTo(200);
        Map<String, Object> p = json(res.getBody());
        assertThat(p.get("name")).isEqualTo("Kaasfondue met appel");
        assertThat(p.get("category")).isEqualTo("hoofdgerechten");
        assertThat(p.get("portions")).isEqualTo(2);
        assertThat((List<?>) p.get("ingredients")).hasSize(2);
        List<?> newProducts = (List<?>) p.get("newProducts");
        assertThat(newProducts).hasSize(1);
        // Geen ruwe key in de response:
        assertThat(res.getBody()).doesNotContain("sk-testkey12345678");

        // Provider-claim: Bearer-key + prompt met het dieet-profiel:
        assertThat(PROVIDER_HEADERS.get("authorization")).isEqualTo("Bearer sk-testkey12345678");
        assertThat(LAST_PROVIDER_BODY.get()).contains("pinda");
        assertThat(LAST_PROVIDER_BODY.get()).contains("melk");
        assertThat(LAST_PROVIDER_BODY.get()).contains("Kipstoofpot");
        assertThat(LAST_PROVIDER_BODY.get()).contains(PRODUCT_ID);
    }

    @Test
    void unconfiguredHouseholdGetsConfigMissing() {
        ResponseEntity<String> res = call(HttpMethod.POST, "/ai/generate-recipe",
                "u-1", "hh-never-configured", "MEMBER", "{}");

        assertThat(res.getStatusCode().value()).isEqualTo(400);
        Map<String, Object> err = json(res.getBody());
        assertThat(err.get("code")).isEqualTo("LLM_CONFIG_MISSING");
    }

    @Test
    void recipeWithAvoidedAllergenIsRefused() {
        configureHousehold("hh-allergen");
        // De "provider" stelt een recept met de pinda-moei voor (allergeen pinda
        // is te voorkomen voor een lid van dit huishouden):
        PROVIDER_RECIPE.set("""
                {"name":"Pindasoep","category":"andere","portions":2,"prepMinutes":10,"cookMinutes":10,
                 "ingredients":[{"productId":"99999999-9999-9999-9999-999999999999",
                                 "name":"pinda-moei","quantity":100,"unit":"gram"}],
                 "steps":["Brouwen."],"newProducts":[]}
                """);

        ResponseEntity<String> res = call(HttpMethod.POST, "/ai/generate-recipe",
                "u-2", "hh-allergen", "MEMBER", "{}");

        assertThat(res.getStatusCode().value()).as(res.getBody()).isEqualTo(502);
        Map<String, Object> err = json(res.getBody());
        assertThat(err.get("code")).isEqualTo("LLM_RESPONSE_INVALID");
        assertThat(String.valueOf(err.get("message"))).contains("allergeen");
    }

    @Test
    void contextOutageIsContextUnavailable() {
        configureHousehold("hh-outage");
        AUTH_DOWN.set(true); // zusterservice faalt

        ResponseEntity<String> res = call(HttpMethod.POST, "/ai/generate-recipe",
                "u-2", "hh-outage", "MEMBER", "{}");

        assertThat(res.getStatusCode().value()).as(res.getBody()).isEqualTo(502);
        Map<String, Object> err = json(res.getBody());
        assertThat(err.get("code")).isEqualTo("CONTEXT_UNAVAILABLE");
    }

    /**
     * Server-side annulering: de app drukt "Annuleer" en stuurt een
     * {@code POST /ai/generate-recipe/cancel} met de zelfde
     * {@code X-Request-Id} als bij de aanvraag → ai-service breekt de
     * in-vlucht-provider-call af (de provider ziet de socket sluiten) — er
     * verbranden geen credits meer nadat de gebruiker opgegeven heeft.
     *
     * <p>De aanvraag zelf is hier een rauwe socket die <b>blijft openstaan</b>
     * (zoals de app die afwacht); de "provider" is een raw-socket-server die
     * "berekent" tot de call wordt geannuleerd.
     */
    @Test
    void cancelRequestAbortsTheLlmCall() throws Exception {
        ServerSocket server = new ServerSocket(0);
        CountDownLatch providerStarted = new CountDownLatch(1);
        CountDownLatch providerFinished = new CountDownLatch(1);
        AtomicBoolean abortSeen = new AtomicBoolean(false);
        AtomicReference<String> note = new AtomicReference<>("onbekend");

        Thread provider = new Thread(() -> {
            try (Socket s = server.accept()) {
                s.setSoTimeout(30_000);
                InputStream in = s.getInputStream();
                StringBuilder hdr = new StringBuilder();
                int c;
                while ((c = in.read()) != -1) {
                    hdr.append((char) c);
                    if (hdr.length() >= 4 && hdr.substring(hdr.length() - 4).equals("\r\n\r\n")) {
                        break;
                    }
                }
                int contentLength = 0;
                for (String line : hdr.toString().split("\r\n")) {
                    if (line.toLowerCase().startsWith("content-length:")) {
                        contentLength = Integer.parseInt(line.substring(15).trim());
                    }
                }
                byte[] body = new byte[contentLength];
                int off = 0;
                while (off < contentLength) {
                    int n = in.read(body, off, contentLength - off);
                    if (n < 0) {
                        abortSeen.set(true);
                        note.set("EOF tijdens request-lezen");
                        return;
                    }
                    off += n;
                }
                providerStarted.countDown();
                int b = in.read(); // blokkerend: "berekenen" tot de call geannuleerd is
                if (b == -1) {
                    abortSeen.set(true);
                    note.set("EOF (socket gesloten door annulering)");
                } else {
                    note.set("ongewoon: data(" + b + ")");
                }
            } catch (Exception e) {
                abortSeen.set(true);
                note.set("exception: " + e.getClass().getSimpleName() + ": " + e.getMessage());
            } finally {
                providerFinished.countDown();
            }
        }, "abort-provider");
        provider.setDaemon(true);
        provider.start();

        // Het test-huishouden wijzen op de trage provider.
        String requestId = java.util.UUID.randomUUID().toString();
        String settingsBody = """
                {"baseUrl":"http://127.0.0.1:%d","apiKey":"sk-abort12345678","model":"gpt-4o"}
                """.formatted(server.getLocalPort());
        ResponseEntity<String> settings = call(HttpMethod.PUT, "/ai/settings",
                "u-owner", "hh-abort", "OWNER", settingsBody);
        assertThat(settings.getStatusCode().value()).as(settings.getBody()).isEqualTo(200);

        // De POST sturen (rauwe socket, blijft open = de app wacht op het
        // antwoord), wachten tot de provider "berekent", en dan "Annuleer"
        // drukken via de cancel-endpoint met de zelfde X-Request-Id.
        String reqBody = "{\"description\":\"vlot iets\",\"category\":\"hoofdgerechten\",\"portions\":2}";
        Socket client = new Socket("127.0.0.1", port);
        try {
            OutputStream out = client.getOutputStream();
            out.write(("POST /ai/generate-recipe HTTP/1.1\r\n"
                    + "Host: 127.0.0.1:" + port + "\r\n"
                    + "X-User-Id: u-2\r\n"
                    + "X-Household-Id: hh-abort\r\n"
                    + "X-Household-Role: MEMBER\r\n"
                    + "X-Request-Id: " + requestId + "\r\n"
                    + "Content-Type: application/json; charset=utf-8\r\n"
                    + "Content-Length: " + reqBody.getBytes(StandardCharsets.UTF_8).length + "\r\n"
                    + "\r\n").getBytes(StandardCharsets.UTF_8));
            out.write(reqBody.getBytes(StandardCharsets.UTF_8));
            out.flush();

            assertThat(providerStarted.await(10, TimeUnit.SECONDS))
                    .as("provider heeft de chat-request ontvangen").isTrue();
            Thread.sleep(200);

            // "Annuleer": dezelfde X-Request-Id op de cancel-endpoint.
            HttpHeaders h = headers("u-2", "hh-abort", "MEMBER");
            h.add("X-Request-Id", requestId);
            ResponseEntity<String> cancel = rest.exchange(
                    "http://localhost:" + port + "/ai/generate-recipe/cancel",
                    HttpMethod.POST, new HttpEntity<>(h), String.class);
            assertThat(cancel.getStatusCode().value()).as(String.valueOf(cancel.getBody())).isEqualTo(204);
        } finally {
            client.close();
        }

        assertThat(providerFinished.await(10, TimeUnit.SECONDS))
                .as("provider zag de annulering (note: " + note.get() + ")").isTrue();
        assertThat(abortSeen).as("note: " + note.get()).isTrue();
        server.close(); // provider klaar: de luister-sokkel mag dicht
    }

    /**
     * Annuleren van een onbekende / andermans request → {@code 404 NOT_FOUND}
     * (tenant-lek vermeden, AGENTS.md: buiten-jouw-tenant = 404).
     */
    @Test
    void cancelUnknownRequestReturns404() {
        HttpHeaders h = headers("u-2", "hh-abort", "MEMBER");
        h.add("X-Request-Id", java.util.UUID.randomUUID().toString());
        ResponseEntity<String> cancel = rest.exchange(
                "http://localhost:" + port + "/ai/generate-recipe/cancel",
                HttpMethod.POST, new HttpEntity<>(h), String.class);
        assertThat(cancel.getStatusCode().value()).as(String.valueOf(cancel.getBody())).isEqualTo(404);
        Map<String, Object> err = json(cancel.getBody());
        assertThat(err.get("code")).isEqualTo("NOT_FOUND");
    }

    @Test
    void malformedProviderAnswerIsInvalidResponse() {
        configureHousehold("hh-malformed");
        PROVIDER_RECIPE.set("Dit is geen JSON, sorry.");

        ResponseEntity<String> res = call(HttpMethod.POST, "/ai/generate-recipe",
                "u-2", "hh-malformed", "MEMBER", "{}");

        assertThat(res.getStatusCode().value()).isEqualTo(502);
        Map<String, Object> err = json(res.getBody());
        assertThat(err.get("code")).isEqualTo("LLM_RESPONSE_INVALID");
    }
}
