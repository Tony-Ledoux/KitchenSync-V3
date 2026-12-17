package be.kitchensync.recipe;

import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.data.mongodb.core.MongoTemplate;
import org.springframework.data.mongodb.core.query.Query;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.web.client.ResponseErrorHandler;
import org.springframework.web.client.RestTemplate;
import org.testcontainers.containers.MongoDBContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import tools.jackson.core.JacksonException;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.time.Instant;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Integratie (Testcontainers, echte MongoDB) voor de recept-ratings uit
 * API.md §4 (v0.1.31):
 *
 * - upsert per profiel: zelf (user-id) of namens een kindprofiel;
 * - kindvalidatie via auth-service (mock-HTTP-server): geldig kind in
 *   dit huishouden = ok; onbekend/ander huishouden → 404 (anti-lek);
 * - "eenmaal gerate" per kind: tweede ouder = upsert (één record, nieuwe
 *   value + ratedByUserId), géén tweede rating;
 * - ratings op globale én huishoud-recepten; andermans recept → 404;
 * - {@code /ratings/average} (gemiddelde 1 decimaal + count);
 * - {@code DELETE} eigen rating; zonder huishouden-header → 401;
 * - foutformaat conform §1.1.
 */
@Testcontainers
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class RecipeRatingsIntegrationTest {

    private static final String USER = "00000000-0000-4000-8000-0000000000a1";
    private static final String USER2 = "00000000-0000-4000-8000-0000000000a2";
    private static final String HOUSEHOLD = "00000000-0000-4000-8000-0000000000b2";
    private static final String OTHER_HOUSEHOLD = "00000000-0000-4000-8000-0000000000c3";
    private static final String CHILD = "00000000-0000-4000-8000-0000000000e4";

    @Container
    static final MongoDBContainer MONGO = new MongoDBContainer("mongo:8");

    /** Mock auth-service: {@code GET /auth/households/{id}/children}. */
    static final HttpServer AUTH_MOCK = newAuthMock();

    @DynamicPropertySource
    static void overrideProps(DynamicPropertyRegistry registry) {
        registry.add("spring.mongodb.uri", () -> MONGO.getReplicaSetUrl("recipes"));
        registry.add("recipe.auth-base-url",
                () -> "http://127.0.0.1:" + AUTH_MOCK.getAddress().getPort());
    }

    @AfterAll
    static void stopAuthMock() {
        AUTH_MOCK.stop(0);
    }

    @LocalServerPort
    int port;

    @Autowired
    ObjectMapper json;

    @Autowired
    MongoTemplate mongo;

    RestTemplate rest;

    @BeforeEach
    void setUp() {
        // Frisse collecties vóór elke test (JUnit garandeert de volgorde
        // niet; de seed-collecties blijven staan — onschadelijk).
        mongo.remove(new Query(), "recipe_ratings");
        mongo.remove(new Query(), "recipes");
        rest = new RestTemplate(
                new org.springframework.http.client.HttpComponentsClientHttpRequestFactory());
        rest.setErrorHandler(new ResponseErrorHandler() {
            @Override
            public boolean hasError(org.springframework.http.client.ClientHttpResponse response) {
                return false;
            }
        });
    }

    // ── Upsert + lezen ──────────────────────────────────────────────────

    @Test
    void rateForSelfAndList() {
        String recipe = createRecipe(HOUSEHOLD, "Kipstoofpot");
        String body = "{\"value\":4,\"comment\":\"Leuk, even minder ui\"}";
        JsonNode created = jsonNode(exchange("/recipes/" + recipe + "/ratings", HttpMethod.POST,
                new HttpEntity<>(body, jsonAuth(HOUSEHOLD))).getBody());

        assertThat(created.get("profileId").asString()).isEqualTo(USER);
        assertThat(created.get("ratedByUserId").asString()).isEqualTo(USER);
        assertThat(created.get("value").asInt()).isEqualTo(4);
        assertThat(created.get("comment").asString()).isEqualTo("Leuk, even minder ui");

        JsonNode list = jsonNode(get("/recipes/" + recipe + "/ratings", auth(USER, HOUSEHOLD)));
        assertThat(list).hasSize(1);
        assertThat(list.get(0).get("id").asString()).isEqualTo(created.get("id").asString());
    }

    @Test
    void upsertUpdatesValueInsteadOfDuplicating() {
        String recipe = createRecipe(HOUSEHOLD, "Recept");
        postRating(recipe, USER, HOUSEHOLD, "{\"value\":2}");
        JsonNode updated = jsonNode(postRating(recipe, USER, HOUSEHOLD,
                "{\"value\":5,\"comment\":\"Toch heerlijk\"}"));

        JsonNode list = jsonNode(get("/recipes/" + recipe + "/ratings", auth(USER, HOUSEHOLD)));
        assertThat(list).hasSize(1); // upsert, géén tweede record
        assertThat(list.get(0).get("value").asInt()).isEqualTo(5);
        assertThat(list.get(0).get("comment").asString()).isEqualTo("Toch heerlijk");
        assertThat(updated.get("id").asString()).isEqualTo(list.get(0).get("id").asString());
    }

    @Test
    void rateForOwnChildPersistsChildProfile() {
        String recipe = createRecipe(HOUSEHOLD, "Appeltaart");
        JsonNode created = jsonNode(postRating(recipe, USER, HOUSEHOLD,
                "{\"value\":5,\"forProfileId\":\"" + CHILD + "\"}"));

        assertThat(created.get("profileId").asString()).isEqualTo(CHILD);
        assertThat(created.get("ratedByUserId").asString()).isEqualTo(USER);
    }

    @Test
    void secondParentRatingsForSameChildUpsert() {
        String recipe = createRecipe(HOUSEHOLD, "Appeltaart");
        postRating(recipe, USER, HOUSEHOLD,
                "{\"value\":4,\"forProfileId\":\"" + CHILD + "\"}");
        // Tweede ouder:zelfde kind → upsert van dezelfde stem (één record).
        JsonNode updated = jsonNode(postRating(recipe, USER2, HOUSEHOLD,
                "{\"value\":3,\"forProfileId\":\"" + CHILD + "\"}"));

        JsonNode list = jsonNode(get("/recipes/" + recipe + "/ratings", auth(USER, HOUSEHOLD)));
        assertThat(list).hasSize(1);
        assertThat(list.get(0).get("value").asInt()).isEqualTo(3);
        assertThat(list.get(0).get("ratedByUserId").asString()).isEqualTo(USER2);
        assertThat(updated.get("id").asString()).isEqualTo(list.get(0).get("id").asString());
    }

    @Test
    void rateForUnknownChildReturns404() {
        String recipe = createRecipe(HOUSEHOLD, "Recept");
        JsonNode root = jsonNode(exchange("/recipes/" + recipe + "/ratings", HttpMethod.POST,
                new HttpEntity<>("{\"value\":5,\"forProfileId\":\"ander-kind\"}",
                        jsonAuth(HOUSEHOLD))).getBody());
        assertThat(root.get("code").asString()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void rateOnForeignOrMissingRecipeReturns404() {
        String foreign = createRecipe(OTHER_HOUSEHOLD, "Andermans recept");
        JsonNode root = jsonNode(exchange("/recipes/" + foreign + "/ratings", HttpMethod.POST,
                new HttpEntity<>("{\"value\":4}", jsonAuth(HOUSEHOLD))).getBody());
        assertThat(root.get("code").asString()).isEqualTo("RESOURCE_NOT_FOUND");

        JsonNode missing = jsonNode(exchange(
                "/recipes/00000000-0000-4000-8000-00000000ffff/ratings", HttpMethod.POST,
                new HttpEntity<>("{\"value\":4}", jsonAuth(HOUSEHOLD))).getBody());
        assertThat(missing.get("code").asString()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void rateOnGlobalRecipeWorks() {
        String global = seedGlobalRecipe("Globale klassieker");
        postRating(global, USER, HOUSEHOLD, "{\"value\":5}");
        JsonNode list = jsonNode(get("/recipes/" + global + "/ratings", auth(USER, HOUSEHOLD)));
        assertThat(list).hasSize(1);
        assertThat(list.get(0).get("value").asInt()).isEqualTo(5);
    }

    @Test
    void ratingsAreScopedPerHousehold() {
        String recipe = createRecipe(HOUSEHOLD, "Gedeeld recept");
        // Zelfde (globale-achtige) recept-naam in andermans huishouden.
        String otherRecipe = createRecipe(OTHER_HOUSEHOLD, "Gedeeld recept");
        postRating(recipe, USER, HOUSEHOLD, "{\"value\":5}");
        postRating(otherRecipe, USER2, OTHER_HOUSEHOLD, "{\"value\":2}");

        JsonNode own = jsonNode(get("/recipes/" + recipe + "/ratings", auth(USER, HOUSEHOLD)));
        assertThat(own).hasSize(1);
        assertThat(own.get(0).get("value").asInt()).isEqualTo(5);

        JsonNode theirs = jsonNode(get("/recipes/" + otherRecipe + "/ratings",
                auth(USER2, OTHER_HOUSEHOLD)));
        assertThat(theirs).hasSize(1);
        assertThat(theirs.get(0).get("value").asInt()).isEqualTo(2);
    }

    // ── Gemiddelde ──────────────────────────────────────────────────────

    @Test
    void averageRoundsToOneDecimalWithCount() {
        String recipe = createRecipe(HOUSEHOLD, "Recept");
        postRating(recipe, USER, HOUSEHOLD, "{\"value\":4}");
        postRating(recipe, USER2, HOUSEHOLD, "{\"value\":5,\"forProfileId\":\"" + CHILD + "\"}");

        JsonNode avg = jsonNode(get("/recipes/" + recipe + "/ratings/average",
                auth(USER, HOUSEHOLD)));
        assertThat(avg.get("average").asDouble()).isEqualTo(4.5);
        assertThat(avg.get("count").asInt()).isEqualTo(2);
    }

    @Test
    void averageEmptyWhenNoRatings() {
        String recipe = createRecipe(HOUSEHOLD, "Recept");
        JsonNode avg = jsonNode(get("/recipes/" + recipe + "/ratings/average",
                auth(USER, HOUSEHOLD)));
        assertThat(avg.get("average").asDouble()).isZero();
        assertThat(avg.get("count").asInt()).isZero();
    }

    // ── Verwijderen ─────────────────────────────────────────────────────

    @Test
    void deleteOwnRatingThen404() {
        String recipe = createRecipe(HOUSEHOLD, "Recept");
        postRating(recipe, USER, HOUSEHOLD, "{\"value\":3}");

        exchange("/recipes/" + recipe + "/ratings", HttpMethod.DELETE,
                new HttpEntity<>(auth(USER, HOUSEHOLD)));
        JsonNode empty = jsonNode(get("/recipes/" + recipe + "/ratings", auth(USER, HOUSEHOLD)));
        assertThat(empty).isEmpty();

        JsonNode root = jsonNode(exchange("/recipes/" + recipe + "/ratings", HttpMethod.DELETE,
                new HttpEntity<>(auth(USER, HOUSEHOLD))).getBody());
        assertThat(root.get("code").asString()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void deleteChildRatingByProfileId() {
        String recipe = createRecipe(HOUSEHOLD, "Recept");
        postRating(recipe, USER, HOUSEHOLD,
                "{\"value\":5,\"forProfileId\":\"" + CHILD + "\"}");

        exchange("/recipes/" + recipe + "/ratings?profileId=" + CHILD, HttpMethod.DELETE,
                new HttpEntity<>(auth(USER, HOUSEHOLD)));
        JsonNode empty = jsonNode(get("/recipes/" + recipe + "/ratings", auth(USER, HOUSEHOLD)));
        assertThat(empty).isEmpty();
    }

    // ── Authenticatie / validatie ───────────────────────────────────────

    @Test
    void postWithoutHouseholdReturns401() {
        String recipe = createRecipe(HOUSEHOLD, "Recept");
        HttpHeaders h = new HttpHeaders();
        h.set("X-User-Id", USER);
        h.setContentType(MediaType.APPLICATION_JSON);
        JsonNode root = jsonNode(exchange("/recipes/" + recipe + "/ratings", HttpMethod.POST,
                new HttpEntity<>("{\"value\":4}", h)).getBody());
        assertThat(root.get("code").asString()).isEqualTo("UNAUTHENTICATED");
    }

    @Test
    void invalidValueReturns400WithField() {
        String recipe = createRecipe(HOUSEHOLD, "Recept");
        JsonNode root = jsonNode(exchange("/recipes/" + recipe + "/ratings", HttpMethod.POST,
                new HttpEntity<>("{\"value\":7}", jsonAuth(HOUSEHOLD))).getBody());
        assertThat(root.get("code").asString()).isEqualTo("VALIDATION_ERROR");
        assertThat(root.get("details").hasNonNull("value")).isTrue();
    }

    // ── Helpers ─────────────────────────────────────────────────────────

    private static HttpServer newAuthMock() {
        HttpServer server;
        try {
            server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        } catch (java.io.IOException ex) {
            throw new IllegalStateException("Auth-mock server kan niet starten", ex);
        }
        String body = "[{\"childId\":\"" + CHILD + "\",\"name\":\"Emma\","
                + "\"birthDate\":null,\"allergens\":[],\"avoidProducts\":[],\"scheduleRef\":null}]";
        server.createContext("/auth/", exchange -> {
            byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
            exchange.getResponseHeaders().set("Content-Type", "application/json");
            exchange.sendResponseHeaders(200, bytes.length);
            try (OutputStream os = exchange.getResponseBody()) {
                os.write(bytes);
            }
        });
        server.start();
        return server;
    }

    private JsonNode jsonNode(String body) {
        try {
            return json.readTree(body);
        } catch (JacksonException e) {
            throw new RuntimeException("JSON-parse mislukt: " + body, e);
        }
    }

    private String get(String path, HttpHeaders headers) {
        return exchange(path, HttpMethod.GET, new HttpEntity<>(headers)).getBody();
    }

    /** POST-rating; geeft de raw response-body terug (succès- én fout-cases). */
    private String postRating(String recipeId, String user, String household, String body) {
        return exchange("/recipes/" + recipeId + "/ratings", HttpMethod.POST,
                new HttpEntity<>(body, jsonAuth(household, user))).getBody();
    }

    private HttpHeaders jsonAuth(String household) {
        return jsonAuth(household, USER);
    }

    private HttpHeaders jsonAuth(String household, String user) {
        HttpHeaders h = new HttpHeaders();
        h.set("X-User-Id", user);
        h.set("X-Household-Id", household);
        h.set("X-Household-Role", "OWNER");
        h.setContentType(MediaType.APPLICATION_JSON);
        return h;
    }

    private String createRecipe(String household, String name) {
        HttpHeaders h = jsonAuth(household);
        String responseBody = exchange("/recipes", HttpMethod.POST,
                new HttpEntity<>("{\"name\":\"" + name + "\",\"portions\":2}", h)).getBody();
        return jsonNode(responseBody).get("id").asString();
    }

    /** Zet een <b>globaal</b> recept rechtstreeks in Mongo (geén API-call). */
    private String seedGlobalRecipe(String name) {
        be.kitchensync.recipe.domain.Recipe r = new be.kitchensync.recipe.domain.Recipe();
        r.setId(java.util.UUID.randomUUID().toString());
        r.setHouseholdId(null);
        r.setName(name);
        r.setSteps(java.util.List.of("Stap 1."));
        r.setPortions(2);
        Instant now = Instant.now();
        r.setCreatedAt(now);
        r.setUpdatedAt(now);
        mongo.save(r);
        return r.getId();
    }

    private HttpHeaders auth(String user, String household) {
        HttpHeaders h = new HttpHeaders();
        h.set("X-User-Id", user);
        h.set("X-Household-Id", household);
        h.set("X-Household-Role", "OWNER");
        return h;
    }

    private org.springframework.http.ResponseEntity<String> exchange(String path, HttpMethod method,
                                                                      HttpEntity<?> entity) {
        return rest.exchange("http://localhost:" + port + path, method, entity, String.class);
    }
}
