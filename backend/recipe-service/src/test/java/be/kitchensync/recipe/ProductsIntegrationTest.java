package be.kitchensync.recipe;

import be.kitchensync.recipe.service.ProductCatalog;
import tools.jackson.core.JacksonException;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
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
import org.testcontainers.containers.MongoDBContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Integratie (Testcontainers, echte MongoDB) voor de productcatalogus
 * uit API.md §4:
 *
 * - seed 40 globale producten + 8 categorieën bij opstart;
 * - {@code GET /recipes/products}: globaal + eigen huishouden, filters,
 *   paginatie ({@code content/totalElements/...});
 * - {@code GET /recipes/product-categories}: 8 categorieën;
 * - {@code POST /recipes/products}: huishoud-product, categorie-validatie;
 * - {@code PATCH}/{@code DELETE}: alleen eigen; globaal → 404 (anti-lek);
 * - soft-delete: na DELETE niet meer in lijst, wél nog oplosbaar;
 * - foutformaat conform §1.1.
 */
@Testcontainers
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class ProductsIntegrationTest {

    private static final String USER = "00000000-0000-4000-8000-0000000000a1";
    private static final String HOUSEHOLD = "00000000-0000-4000-8000-0000000000b2";
    private static final String OTHER_HOUSEHOLD = "00000000-0000-4000-8000-0000000000c3";

    @Container
    static final MongoDBContainer MONGO = new MongoDBContainer("mongo:8");

    @DynamicPropertySource
    static void overrideProps(DynamicPropertyRegistry registry) {
        registry.add("spring.mongodb.uri", () -> MONGO.getReplicaSetUrl("recipes"));
    }

    @LocalServerPort
    int port;

    @Autowired
    ObjectMapper json;

    @Autowired
    org.springframework.data.mongodb.core.MongoTemplate mongo;

    RestTemplate rest;

    @BeforeEach
    void setUp() {
        // Isolatie: tests in deze klasse delen één MongoDB en JUnit garandeert
        // de testvolgorde niet — wis vóór elke test alle huishoud-producten
        // zodat elke test start met alleen de 40 ge-seedde globale producten
        // (anders telt bv. seeds40GlobalProducts ook producten van eerdere tests).
        mongo.remove(new org.springframework.data.mongodb.core.query.Query(
                        new org.springframework.data.mongodb.core.query.Criteria()
                                .and("householdId").ne(null)),
                "products");
        rest = new RestTemplate(
                new org.springframework.http.client.HttpComponentsClientHttpRequestFactory());
        rest.setErrorHandler(new org.springframework.web.client.ResponseErrorHandler() {
            @Override
            public boolean hasError(org.springframework.http.client.ClientHttpResponse response) {
                return false;
            }
        });
    }

    // ── Seed + categorieën ──────────────────────────────────────────────

    @Test
    void seeds40GlobalProducts() {
        JsonNode root = jsonNode(get("/recipes/products?size=100", auth(HOUSEHOLD)));
        assertThat(root.get("totalElements").asLong()).isEqualTo(40);
        assertThat(root.get("content").isArray()).isTrue();

        for (JsonNode p : root.get("content")) {
            assertThat(p.get("id").asString()).isNotBlank();
            assertThat(p.get("global").asBoolean()).isTrue();
            assertThat(p.get("name").asString()).isNotBlank();
            assertThat(p.get("category").asString()).isNotBlank();
            assertThat(p.get("unit").asString()).isNotBlank();
            assertThat(p.get("allergens").isArray()).isTrue();
            assertThat(p.get("storage").hasNonNull("preferred")).isTrue();
            assertThat(p.get("storage").hasNonNull("closed")).isTrue();
        }
    }

    @Test
    void productCategoriesReturns8() {
        JsonNode root = jsonNode(get("/recipes/product-categories", auth(HOUSEHOLD)));
        assertThat(root.isArray()).isTrue();
        assertThat(root).hasSize(8);
        for (JsonNode c : root) {
            assertThat(c.get("id").asString()).isNotBlank();
            assertThat(c.get("name").asString()).isNotBlank();
        }
    }

    @Test
    void productCategoriesWithoutAuthReturns401() {
        JsonNode root = jsonNode(get("/recipes/product-categories", new HttpHeaders()));
        assertThat(root.get("code").asString()).isEqualTo("UNAUTHENTICATED");
    }

    @Test
    void listWithoutHouseholdOnlyReturnsGlobals() {
        String createdId = createProduct(HOUSEHOLD, "Eigene banaan", "groenten-fruit");

        JsonNode root = jsonNode(get("/recipes/products?search=baan", authNoHousehold(USER)));
        for (JsonNode p : root.get("content")) {
            assertThat(p.get("id").asString()).isNotEqualTo(createdId);
        }
    }

    @Test
    void scopeGlobalAndHouseholdFilterCleanly() {
        createProduct(HOUSEHOLD, "Eigene peer", "groenten-fruit");

        // scope=global: alleen de 40 ge-seedde globalen; eigen product uit,
        // en de tellers zijn correct (het doel van de scope-param:
        // paginatie m.b.t. de globale subset).
        JsonNode global = jsonNode(get("/recipes/products?scope=global&size=100", auth(HOUSEHOLD)));
        assertThat(global.get("totalElements").asLong()).isEqualTo(40);
        for (JsonNode p : global.get("content")) {
            assertThat(p.get("global").asBoolean()).isTrue();
        }

        // scope=household: alleen het eigen product.
        JsonNode own = jsonNode(get("/recipes/products?scope=household", auth(HOUSEHOLD)));
        assertThat(own.get("totalElements").asLong()).isEqualTo(1);
        assertThat(own.get("content").get(0).get("global").asBoolean()).isFalse();

        // Zonder huishouden + scope=household → leeg resultaat, géén fout.
        JsonNode noHh = jsonNode(get("/recipes/products?scope=household", authNoHousehold(USER)));
        assertThat(noHh.get("totalElements").asLong()).isZero();

        // Onbekende scope → 400 VALIDATION_ERROR (contract §1.1).
        JsonNode bad = jsonNode(get("/recipes/products?scope=alles", auth(HOUSEHOLD)));
        assertThat(bad.get("code").asString()).isEqualTo("VALIDATION_ERROR");
    }

    // ── Filters ─────────────────────────────────────────────────────────

    @Test
    void scopeGlobalDoesNotDropSearchFilter() {
        // Regresstest: scope=global mocht de search-filter laten vallen
        // (applyScope bouwde een nieuw where-blok → zoekterm verdween).
        // De profiel-picker (frontend) stuurt altijd scope=global + search.
        createProduct(HOUSEHOLD, "Eigene banaan", "groenten-fruit");

        JsonNode global = jsonNode(get("/recipes/products?scope=global&search=baan", auth(HOUSEHOLD)));
        for (JsonNode p : global.get("content")) {
            assertThat(p.get("global").asBoolean()).isTrue();
            assertThat(p.get("name").asString().toLowerCase()).contains("baan");
        }

        // scope=global + niet-bestaande naam → leeg (search is actief,
        // niet genegeerd).
        JsonNode none = jsonNode(get("/recipes/products?scope=global&search=geen-dit-woord-xxx", auth(HOUSEHOLD)));
        assertThat(none.get("totalElements").asLong()).isZero();

        // scope=household + search: het eigen product vindt zichzelf.
        JsonNode own = jsonNode(get("/recipes/products?scope=household&search=BANAAN", auth(HOUSEHOLD)));
        assertThat(own.get("totalElements").asLong()).isEqualTo(1);
        assertThat(own.get("content").get(0).get("name").asString()).isEqualTo("Eigene banaan");
    }

    @Test
    void searchFiltersByNameCaseInsensitive() {
        JsonNode root = jsonNode(get("/recipes/products?search=MELK", auth(HOUSEHOLD)));
        assertThat(root.get("content")).isNotEmpty();
        for (JsonNode p : root.get("content")) {
            assertThat(p.get("name").asString().toLowerCase()).contains("melk");
        }
    }

    @Test
    void categoryFilterReturnsOnlyThatCategory() {
        String zuivelId = ProductCatalog.categoryIdFor("zuivel-kaas-eieren").toString();
        JsonNode root = jsonNode(get("/recipes/products?category=" + zuivelId, auth(HOUSEHOLD)));
        assertThat(root.get("content")).isNotEmpty();
        for (JsonNode p : root.get("content")) {
            assertThat(p.get("category").asString()).isEqualTo(zuivelId);
        }
    }

    // ── CRUD + tenancy ──────────────────────────────────────────────────

    @Test
    void createThenGetOwnProduct() {
        String id = createProduct(HOUSEHOLD, "Eigene sojaschil", "conserven-sauzen-kruiden");

        JsonNode fetched = jsonNode(get("/recipes/products/" + id, auth(HOUSEHOLD)));
        assertThat(fetched.get("id").asString()).isEqualTo(id);
        assertThat(fetched.get("global").asBoolean()).isFalse();
        assertThat(fetched.get("householdId").asString()).isEqualTo(HOUSEHOLD);
        assertThat(fetched.get("name").asString()).isEqualTo("Eigene sojaschil");
    }

    @Test
    void createWithUnknownCategoryReturns400() {
        HttpHeaders h = auth(HOUSEHOLD);
        h.setContentType(MediaType.APPLICATION_JSON);
        String body = """
                {"name":"X","category":"niet-bestaand","unit":"gram"}
                """;
        String responseBody = exchange("/recipes/products", HttpMethod.POST,
                new HttpEntity<>(body, h)).getBody();
        JsonNode root = jsonNode(responseBody);
        assertThat(root.get("code").asString()).isEqualTo("VALIDATION_ERROR");
        assertThat(root.get("details").hasNonNull("category")).isTrue();
    }

    @Test
    void createWithoutHouseholdReturns401() {
        HttpHeaders h = authNoHousehold(USER);
        h.setContentType(MediaType.APPLICATION_JSON);
        String body = """
                {"name":"X","category":"conserven-sauzen-kruiden","unit":"gram"}
                """;
        JsonNode root = jsonNode(exchange("/recipes/products", HttpMethod.POST,
                new HttpEntity<>(body, h)).getBody());
        assertThat(root.get("code").asString()).isEqualTo("UNAUTHENTICATED");
    }

    @Test
    void otherHouseholdReadReturns404() {
        String id = createProduct(HOUSEHOLD, "Privé", "conserven-sauzen-kruiden");
        JsonNode root = jsonNode(get("/recipes/products/" + id, auth(OTHER_HOUSEHOLD)));
        assertThat(root.get("code").asString()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void patchGlobalProductReturns404() {
        String globalId = firstGlobalId(auth(HOUSEHOLD));
        HttpHeaders h = auth(HOUSEHOLD);
        h.setContentType(MediaType.APPLICATION_JSON);
        String body = """
                {"name":"Hacked"}
                """;
        JsonNode root = jsonNode(exchange("/recipes/products/" + globalId, HttpMethod.PATCH,
                new HttpEntity<>(body, h)).getBody());
        assertThat(root.get("code").asString()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void deleteGlobalProductReturns404() {
        String globalId = firstGlobalId(auth(HOUSEHOLD));
        JsonNode root = jsonNode(exchange("/recipes/products/" + globalId, HttpMethod.DELETE,
                new HttpEntity<>(auth(HOUSEHOLD))).getBody());
        assertThat(root.get("code").asString()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void deleteOwnProductIsSoftAndHidesFromList() {
        String id = createProduct(HOUSEHOLD, "Te verwijderen", "conserven-sauzen-kruiden");

        String delBody = exchange("/recipes/products/" + id, HttpMethod.DELETE,
                new HttpEntity<>(auth(HOUSEHOLD))).getBody();
        // 204 heeft géén body — dat is de bevestiging.
        assertThat(delBody).isNullOrEmpty();

        JsonNode list = jsonNode(get("/recipes/products?search=Te%20verwijderen", auth(HOUSEHOLD)));
        assertThat(list.get("content")).isEmpty();

        JsonNode fetched = jsonNode(get("/recipes/products/" + id, auth(HOUSEHOLD)));
        assertThat(fetched.get("deleted").asBoolean()).isTrue();
    }

    @Test
    void deleteOwnProductOtherHouseholdReturns404() {
        String id = createProduct(HOUSEHOLD, "Privé2", "conserven-sauzen-kruiden");
        JsonNode root = jsonNode(exchange("/recipes/products/" + id, HttpMethod.DELETE,
                new HttpEntity<>(auth(OTHER_HOUSEHOLD))).getBody());
        assertThat(root.get("code").asString()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    // ── Helpers ─────────────────────────────────────────────────────────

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

    private String firstGlobalId(HttpHeaders headers) {
        JsonNode root = jsonNode(get("/recipes/products?size=1", headers));
        return root.get("content").get(0).get("id").asString();
    }

    private String createProduct(String household, String name, String categorySlug) {
        String categoryId = ProductCatalog.categoryIdFor(categorySlug).toString();
        HttpHeaders h = auth(household);
        h.setContentType(MediaType.APPLICATION_JSON);
        String body = """
                {"name":"%s","category":"%s","unit":"gram","allergens":[],"storage":{"preferred":"KAST","closed":{"KAST":"EXP"}}}
                """.formatted(name, categoryId);
        String responseBody = exchange("/recipes/products", HttpMethod.POST,
                new HttpEntity<>(body, h)).getBody();
        return jsonNode(responseBody).get("id").asString();
    }

    private HttpHeaders auth(String household) {
        HttpHeaders h = new HttpHeaders();
        h.set("X-User-Id", USER);
        h.set("X-Household-Id", household);
        h.set("X-Household-Role", "OWNER");
        return h;
    }

    private HttpHeaders authNoHousehold(String user) {
        HttpHeaders h = new HttpHeaders();
        h.set("X-User-Id", user);
        return h;
    }

    private ResponseEntity<String> exchange(String path, HttpMethod method, HttpEntity<?> entity) {
        return rest.exchange("http://localhost:" + port + path, method, entity, String.class);
    }
}
