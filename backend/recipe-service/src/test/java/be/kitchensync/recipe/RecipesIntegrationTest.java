package be.kitchensync.recipe;

import be.kitchensync.recipe.domain.Recipe;
import tools.jackson.core.JacksonException;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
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

import java.time.Instant;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Integratie (Testcontainers, echte MongoDB) voor de recepten uit API.md §4:
 *
 * - {@code POST /recipes}: huishoud-recept, ingredient-validatie
 *   (productId óf customName, quantity > 0, unit verplicht);
 * - {@code GET /recipes}: alleen eigen huishoud-recepten (anderhuis → 404),
 *   search + sort;
 * - {@code PATCH /recipes/{id}}: tri-state (null/""/leeg/0); globaal of
 *   andermans → 404 (anti-lek);
 * - {@code DELETE /recipes/{id}}: hard-delete; globaal/andermans → 404;
 * - {@code POST /recipes/{id}/fork}: globaal → kopie met nieuw id +
 *   originRecipeId; eigen recept → 404;
 * - {@code PUT /recipes/{id}/photos}: volledige galerij-vervanging,
 *   mainPhotoRef moet in de lijst staan;
 * - {@code GET /recipes/catalog}: globale catalogus (auth-only);
 * - foutformaat conform §1.1.
 */
@Testcontainers
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class RecipesIntegrationTest {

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
    MongoTemplate mongo;

    RestTemplate rest;

    @BeforeEach
    void setUp() {
        // De recipes-collectie is géén seed-collectie: wis vóór elke test
        // zodat elke test start met een lege collectie (JUnit garandeert
        // de testvolgorde niet).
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

    // ── Create ──────────────────────────────────────────────────────────

    @Test
    void createThenGetOwnRecipe() {
        HttpHeaders h = auth(HOUSEHOLD);
        h.setContentType(MediaType.APPLICATION_JSON);
        String body = """
                {
                  "name": "Kipstoofpot",
                  "description": "Tranquille zondagmaaltijd",
                  "portions": 4,
                  "prepMinutes": 20,
                  "cookMinutes": 90,
                  "ingredients": [
                    {"productId": "p1", "quantity": 800, "unit": "gram"},
                    {"customName": "Vleesbouillon", "quantity": 1, "unit": "liter"}
                  ],
                  "steps": ["Snijd de kip.", "Stoof 90 min."]
                }
                """;
        String responseBody = exchange("/recipes", HttpMethod.POST,
                new HttpEntity<>(body, h)).getBody();
        JsonNode created = jsonNode(responseBody);
        assertThat(created.get("id").asString()).isNotBlank();
        assertThat(created.get("global").asBoolean()).isFalse();
        assertThat(created.get("householdId").asString()).isEqualTo(HOUSEHOLD);

        JsonNode fetched = jsonNode(get("/recipes/" + created.get("id").asString(), auth(HOUSEHOLD)));
        assertThat(fetched.get("name").asString()).isEqualTo("Kipstoofpot");
        assertThat(fetched.get("description").asString()).isEqualTo("Tranquille zondagmaaltijd");
        assertThat(fetched.get("portions").asInt()).isEqualTo(4);
        assertThat(fetched.get("prepMinutes").asInt()).isEqualTo(20);
        assertThat(fetched.get("cookMinutes").asInt()).isEqualTo(90);
        assertThat(fetched.get("ingredients")).hasSize(2);
        assertThat(fetched.get("ingredients").get(0).get("productId").asString()).isEqualTo("p1");
        assertThat(fetched.get("ingredients").get(1).get("customName").asString()).isEqualTo("Vleesbouillon");
        assertThat(fetched.get("steps")).hasSize(2);
        assertThat(fetched.get("photoRefs").isArray()).isTrue();
        assertThat(fetched.get("photoRefs").isEmpty()).isTrue();
        assertThat(fetched.hasNonNull("createdAt")).isTrue();
    }

    @Test
    void createWithoutHouseholdReturns401() {
        HttpHeaders h = authNoHousehold(USER);
        h.setContentType(MediaType.APPLICATION_JSON);
        JsonNode root = jsonNode(exchange("/recipes", HttpMethod.POST,
                new HttpEntity<>("{\"name\":\"X\",\"portions\":2}", h)).getBody());
        assertThat(root.get("code").asString()).isEqualTo("UNAUTHENTICATED");
    }

    @Test
    void createWithIngredientWithoutProductOrNameReturns400() {
        HttpHeaders h = auth(HOUSEHOLD);
        h.setContentType(MediaType.APPLICATION_JSON);
        String body = """
                {"name":"X","portions":2,
                 "ingredients":[{"quantity":1,"unit":"gram"}]}
                """;
        JsonNode root = jsonNode(exchange("/recipes", HttpMethod.POST,
                new HttpEntity<>(body, h)).getBody());
        assertThat(root.get("code").asString()).isEqualTo("VALIDATION_ERROR");
        assertThat(root.get("details").hasNonNull("ingredients")).isTrue();
    }

    @Test
    void createWithZeroQuantityReturns400() {
        HttpHeaders h = auth(HOUSEHOLD);
        h.setContentType(MediaType.APPLICATION_JSON);
        String body = """
                {"name":"X","portions":2,
                 "ingredients":[{"customName":"Zout","quantity":0,"unit":"gram"}]}
                """;
        JsonNode root = jsonNode(exchange("/recipes", HttpMethod.POST,
                new HttpEntity<>(body, h)).getBody());
        assertThat(root.get("code").asString()).isEqualTo("VALIDATION_ERROR");
    }

    @Test
    void createWithoutPortionsReturns400() {
        HttpHeaders h = auth(HOUSEHOLD);
        h.setContentType(MediaType.APPLICATION_JSON);
        JsonNode root = jsonNode(exchange("/recipes", HttpMethod.POST,
                new HttpEntity<>("{\"name\":\"X\"}", h)).getBody());
        assertThat(root.get("code").asString()).isEqualTo("VALIDATION_ERROR");
        assertThat(root.get("details").hasNonNull("portions")).isTrue();
    }

    @Test
    void createWithCategoryPersistsNormalizedSlug() {
        HttpHeaders h = auth(HOUSEHOLD);
        h.setContentType(MediaType.APPLICATION_JSON);
        // Hoofdletters + spatie → moet normaliseren naar de lowercase-slug.
        String body = """
                {"name":"Kaasfondue","portions":2,
                 "category":"Hoofdmaaltijd",
                 "ingredients":[{"customName":"Kaas","quantity":100,"unit":"gram"}],
                 "steps":["Ras de kaas."]}
                """;
        JsonNode created = jsonNode(exchange("/recipes", HttpMethod.POST,
                new HttpEntity<>(body, h)).getBody());
        assertThat(created.get("category").asString()).isEqualTo("hoofdmaaltijd");

        JsonNode fetched = jsonNode(get("/recipes/" + created.get("id").asString(), auth(HOUSEHOLD)));
        assertThat(fetched.get("category").asString()).isEqualTo("hoofdmaaltijd");
    }

    @Test
    void createWithoutCategoryLeavesItEmpty() {
        HttpHeaders h = auth(HOUSEHOLD);
        h.setContentType(MediaType.APPLICATION_JSON);
        String body = """
                {"name":"ZonderCategorie","portions":2,
                 "ingredients":[{"customName":"Zout","quantity":1,"unit":"gram"}],
                 "steps":["Eet op."]}
                """;
        JsonNode created = jsonNode(exchange("/recipes", HttpMethod.POST,
                new HttpEntity<>(body, h)).getBody());
        assertThat(created.get("category").isNull() || created.get("category").asString().isBlank()).isTrue();
    }

    @Test
    void createWithUnknownCategoryReturns400() {
        HttpHeaders h = auth(HOUSEHOLD);
        h.setContentType(MediaType.APPLICATION_JSON);
        String body = """
                {"name":"X","portions":2,"category":"vliegtuig",
                 "ingredients":[{"customName":"Zout","quantity":1,"unit":"gram"}],
                 "steps":["Eet op."]}
                """;
        JsonNode root = jsonNode(exchange("/recipes", HttpMethod.POST,
                new HttpEntity<>(body, h)).getBody());
        assertThat(root.get("code").asString()).isEqualTo("VALIDATION_ERROR");
        assertThat(root.get("details").hasNonNull("category")).isTrue();
    }

    // ── List ────────────────────────────────────────────────────────────

    @Test
    void listShowsOnlyOwnHouseholdRecipes() {
        createRecipe(HOUSEHOLD, "Eigen recept");
        createRecipe(OTHER_HOUSEHOLD, "Andermans recept");

        JsonNode own = jsonNode(get("/recipes", auth(HOUSEHOLD)));
        assertThat(own.get("totalElements").asLong()).isEqualTo(1);
        assertThat(own.get("content").get(0).get("name").asString()).isEqualTo("Eigen recept");

        JsonNode other = jsonNode(get("/recipes", auth(OTHER_HOUSEHOLD)));
        assertThat(other.get("totalElements").asLong()).isEqualTo(1);
        assertThat(other.get("content").get(0).get("name").asString()).isEqualTo("Andermans recept");
    }

    @Test
    void listWithoutHouseholdIsEmpty() {
        createRecipe(HOUSEHOLD, "Eigen recept");
        JsonNode root = jsonNode(get("/recipes", authNoHousehold(USER)));
        assertThat(root.get("totalElements").asLong()).isZero();
    }

    @Test
    void listSearchFiltersByNameCaseInsensitive() {
        createRecipe(HOUSEHOLD, "Kipstoofpot");
        createRecipe(HOUSEHOLD, "Banaanpannenkoek");

        JsonNode root = jsonNode(get("/recipes?search=kip", auth(HOUSEHOLD)));
        assertThat(root.get("totalElements").asLong()).isEqualTo(1);
        assertThat(root.get("content").get(0).get("name").asString()).isEqualTo("Kipstoofpot");
    }

    @Test
    void listCategoryFilterReturnsOnlyThatCategory() {
        createRecipeWithCategory(HOUSEHOLD, "Soep van de dag", "hoofdmaaltijd");
        createRecipeWithCategory(HOUSEHOLD, "Kokosmelkshake", "drank");
        createRecipe(HOUSEHOLD, "Ongecategoriseerd");

        JsonNode root = jsonNode(get("/recipes?category=drank", auth(HOUSEHOLD)));
        assertThat(root.get("totalElements").asLong()).isEqualTo(1);
        assertThat(root.get("content").get(0).get("name").asString()).isEqualTo("Kokosmelkshake");

        // Slug-match is case-insensitief (zelfde conventie als het schrijven).
        JsonNode upper = jsonNode(get("/recipes?category=DRANK", auth(HOUSEHOLD)));
        assertThat(upper.get("totalElements").asLong()).isEqualTo(1);
    }

    @Test
    void listWithUnknownCategoryReturns400() {
        JsonNode root = jsonNode(get("/recipes?category=vliegtuig", auth(HOUSEHOLD)));
        assertThat(root.get("code").asString()).isEqualTo("VALIDATION_ERROR");
        assertThat(root.get("details").hasNonNull("category")).isTrue();
    }

    @Test
    void listSortByNameAscending() {
        createRecipe(HOUSEHOLD, "Banaanpannenkoek");
        createRecipe(HOUSEHOLD, "Aperitiefbitter");

        JsonNode root = jsonNode(get("/recipes?sort=name", auth(HOUSEHOLD)));
        assertThat(root.get("content").get(0).get("name").asString()).isEqualTo("Aperitiefbitter");
        assertThat(root.get("content").get(1).get("name").asString()).isEqualTo("Banaanpannenkoek");
    }

    @Test
    void listWithUnknownSortFieldReturns400() {
        JsonNode root = jsonNode(get("/recipes?sort=porties", auth(HOUSEHOLD)));
        assertThat(root.get("code").asString()).isEqualTo("VALIDATION_ERROR");
        assertThat(root.get("details").hasNonNull("sort")).isTrue();
    }

    // ── Tenancy (read/write) ───────────────────────────────────────────

    @Test
    void getOtherHouseholdRecipeReturns404() {
        String id = createRecipe(HOUSEHOLD, "Privé");
        JsonNode root = jsonNode(get("/recipes/" + id, auth(OTHER_HOUSEHOLD)));
        assertThat(root.get("code").asString()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void getWithoutUserReturns401() {
        String id = createRecipe(HOUSEHOLD, "Privé");
        JsonNode root = jsonNode(get("/recipes/" + id, new HttpHeaders()));
        assertThat(root.get("code").asString()).isEqualTo("UNAUTHENTICATED");
    }

    // ── Patch (tri-state) ───────────────────────────────────────────────

    @Test
    void patchOwnRecipeAppliesTriState() {
        String id = createRecipe(HOUSEHOLD, "Originele naam");
        HttpHeaders h = auth(HOUSEHOLD);
        h.setContentType(MediaType.APPLICATION_JSON);
        // name null = ongewijzigd; description "" = wissen; portions 4;
        // prepMinutes 0 = wissen; cookMinutes 15; ingredients = vervangen.
        String body = """
                {
                  "description": "",
                  "portions": 4,
                  "prepMinutes": 0,
                  "cookMinutes": 15,
                  "ingredients": [{"customName":"Nieuw","quantity":2,"unit":"gram"}],
                  "steps": ["Nieuwe stap."]
                }
                """;
        JsonNode updated = jsonNode(exchange("/recipes/" + id, HttpMethod.PATCH,
                new HttpEntity<>(body, h)).getBody());
        assertThat(updated.get("name").asString()).isEqualTo("Originele naam");
        assertThat(updated.hasNonNull("description")).as("description gewist → absent/null").isFalse();
        assertThat(updated.get("portions").asInt()).isEqualTo(4);
        assertThat(updated.hasNonNull("prepMinutes")).as("prepMinutes gewist").isFalse();
        assertThat(updated.get("cookMinutes").asInt()).isEqualTo(15);
        assertThat(updated.get("ingredients")).hasSize(1);
        assertThat(updated.get("ingredients").get(0).get("customName").asString()).isEqualTo("Nieuw");
        assertThat(updated.get("steps")).hasSize(1);
    }

    @Test
    void patchBlankNameReturns400() {
        String id = createRecipe(HOUSEHOLD, "Naam");
        HttpHeaders h = auth(HOUSEHOLD);
        h.setContentType(MediaType.APPLICATION_JSON);
        JsonNode root = jsonNode(exchange("/recipes/" + id, HttpMethod.PATCH,
                new HttpEntity<>("{\"name\":\"\"}", h)).getBody());
        assertThat(root.get("code").asString()).isEqualTo("VALIDATION_ERROR");
        assertThat(root.get("details").hasNonNull("name")).isTrue();
    }

    @Test
    void patchGlobalRecipeReturns404() {
        String globalId = seedGlobalRecipe("Globaal", null);
        HttpHeaders h = auth(HOUSEHOLD);
        h.setContentType(MediaType.APPLICATION_JSON);
        JsonNode root = jsonNode(exchange("/recipes/" + globalId, HttpMethod.PATCH,
                new HttpEntity<>("{\"name\":\"Hacked\"}", h)).getBody());
        assertThat(root.get("code").asString()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void patchOtherHouseholdRecipeReturns404() {
        String id = createRecipe(OTHER_HOUSEHOLD, "Privé2");
        HttpHeaders h = auth(HOUSEHOLD);
        h.setContentType(MediaType.APPLICATION_JSON);
        JsonNode root = jsonNode(exchange("/recipes/" + id, HttpMethod.PATCH,
                new HttpEntity<>("{\"name\":\"Hacked\"}", h)).getBody());
        assertThat(root.get("code").asString()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    // ── Delete (hard) ───────────────────────────────────────────────────

    @Test
    void deleteOwnRecipeRemovesIt() {
        String id = createRecipe(HOUSEHOLD, "Te verwijderen");

        String delBody = exchange("/recipes/" + id, HttpMethod.DELETE,
                new HttpEntity<>(auth(HOUSEHOLD))).getBody();
        // 204 heeft géén body — dat is de bevestiging.
        assertThat(delBody).isNullOrEmpty();

        JsonNode gone = jsonNode(get("/recipes/" + id, auth(HOUSEHOLD)));
        assertThat(gone.get("code").asString()).isEqualTo("RESOURCE_NOT_FOUND");

        JsonNode list = jsonNode(get("/recipes", auth(HOUSEHOLD)));
        assertThat(list.get("content")).isEmpty();
    }

    @Test
    void deleteGlobalRecipeReturns404() {
        String globalId = seedGlobalRecipe("Globaal", null);
        JsonNode root = jsonNode(exchange("/recipes/" + globalId, HttpMethod.DELETE,
                new HttpEntity<>(auth(HOUSEHOLD))).getBody());
        assertThat(root.get("code").asString()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void deleteOtherHouseholdRecipeReturns404() {
        String id = createRecipe(OTHER_HOUSEHOLD, "Privé3");
        JsonNode root = jsonNode(exchange("/recipes/" + id, HttpMethod.DELETE,
                new HttpEntity<>(auth(HOUSEHOLD))).getBody());
        assertThat(root.get("code").asString()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    // ── Fork ────────────────────────────────────────────────────────────

    @Test
    void forkGlobalRecipeCreatesHouseholdCopy() {
        String globalId = seedGlobalRecipe("Broodje", "files/" + HOUSEHOLD + "/recipes/x/b.jpg");

        String responseBody = exchange("/recipes/" + globalId + "/fork", HttpMethod.POST,
                new HttpEntity<>(auth(HOUSEHOLD))).getBody();
        JsonNode copy = jsonNode(responseBody);
        assertThat(copy.get("id").asString()).isNotEqualTo(globalId);
        assertThat(copy.get("global").asBoolean()).isFalse();
        assertThat(copy.get("householdId").asString()).isEqualTo(HOUSEHOLD);
        assertThat(copy.get("originRecipeId").asString()).isEqualTo(globalId);
        assertThat(copy.get("name").asString()).isEqualTo("Broodje");
        assertThat(copy.get("ingredients")).hasSize(1);
        assertThat(copy.get("photoRefs")).hasSize(1);
        assertThat(copy.get("mainPhotoRef").asString())
                .isEqualTo("files/" + HOUSEHOLD + "/recipes/x/b.jpg");

        // Bron blijft ongewijzigd (globaal, géén huishouden, géén origin-link).
        JsonNode source = jsonNode(get("/recipes/" + globalId, auth(HOUSEHOLD)));
        assertThat(source.get("householdId").isNull()).isTrue();
        assertThat(source.hasNonNull("originRecipeId")).isFalse();
    }

    @Test
    void forkOwnRecipeReturns404() {
        String id = createRecipe(HOUSEHOLD, "Eigen");
        JsonNode root = jsonNode(exchange("/recipes/" + id + "/fork", HttpMethod.POST,
                new HttpEntity<>(auth(HOUSEHOLD))).getBody());
        assertThat(root.get("code").asString()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    // ── Photos (PUT = volledige vervanging) ─────────────────────────────

    @Test
    void updatePhotosReplacesGallery() {
        String id = createRecipe(HOUSEHOLD, "Met foto's");
        String a = "files/" + HOUSEHOLD + "/recipes/" + id + "/a.jpg";
        String b = "files/" + HOUSEHOLD + "/recipes/" + id + "/b.jpg";

        HttpHeaders h = auth(HOUSEHOLD);
        h.setContentType(MediaType.APPLICATION_JSON);
        JsonNode after = jsonNode(exchange("/recipes/" + id + "/photos", HttpMethod.PUT,
                new HttpEntity<>("{\"photoRefs\":[\"" + a + "\",\"" + b + "\"],\"mainPhotoRef\":\"" + b + "\"}", h)).getBody());
        assertThat(after.get("photoRefs")).hasSize(2);
        assertThat(after.get("photoRefs").get(0).get("ref").asString()).isEqualTo(a);
        assertThat(after.get("photoRefs").get(1).get("ref").asString()).isEqualTo(b);
        assertThat(after.get("mainPhotoRef").asString()).isEqualTo(b);
        assertThat(after.get("photoRefs").get(0).hasNonNull("createdAt")).isTrue();

        // Tweede PUT vervangt de galerij volledig; géén mainPhotoRef = wissen.
        String c = "files/" + HOUSEHOLD + "/recipes/" + id + "/c.jpg";
        JsonNode replaced = jsonNode(exchange("/recipes/" + id + "/photos", HttpMethod.PUT,
                new HttpEntity<>("{\"photoRefs\":[\"" + c + "\"],\"mainPhotoRef\":\"\"}", h)).getBody());
        assertThat(replaced.get("photoRefs")).hasSize(1);
        assertThat(replaced.get("photoRefs").get(0).get("ref").asString()).isEqualTo(c);
        assertThat(replaced.hasNonNull("mainPhotoRef")).isFalse();
    }

    @Test
    void updatePhotosWithMainNotInListReturns400() {
        String id = createRecipe(HOUSEHOLD, "Foutieve main");
        HttpHeaders h = auth(HOUSEHOLD);
        h.setContentType(MediaType.APPLICATION_JSON);
        JsonNode root = jsonNode(exchange("/recipes/" + id + "/photos", HttpMethod.PUT,
                new HttpEntity<>("{\"photoRefs\":[\"files/x/a.jpg\"],\"mainPhotoRef\":\"files/x/b.jpg\"}", h)).getBody());
        assertThat(root.get("code").asString()).isEqualTo("VALIDATION_ERROR");
        assertThat(root.get("details").hasNonNull("mainPhotoRef")).isTrue();
    }

    @Test
    void updatePhotosWithoutRefsReturns400() {
        String id = createRecipe(HOUSEHOLD, "Zonder refs");
        HttpHeaders h = auth(HOUSEHOLD);
        h.setContentType(MediaType.APPLICATION_JSON);
        JsonNode root = jsonNode(exchange("/recipes/" + id + "/photos", HttpMethod.PUT,
                new HttpEntity<>("{\"mainPhotoRef\":\"\"}", h)).getBody());
        assertThat(root.get("code").asString()).isEqualTo("VALIDATION_ERROR");
        assertThat(root.get("details").hasNonNull("photoRefs")).isTrue();
    }

    @Test
    void updatePhotosOtherHouseholdReturns404() {
        String id = createRecipe(OTHER_HOUSEHOLD, "Privé4");
        HttpHeaders h = auth(HOUSEHOLD);
        h.setContentType(MediaType.APPLICATION_JSON);
        JsonNode root = jsonNode(exchange("/recipes/" + id + "/photos", HttpMethod.PUT,
                new HttpEntity<>("{\"photoRefs\":[]}", h)).getBody());
        assertThat(root.get("code").asString()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    // ── Seed (globale receptencatalogus) ────────────────────────────────

    @Autowired
    be.kitchensync.recipe.service.RecipeSeed recipeSeed;

    @Test
    void seedsFourGlobalRecipesReferencingCatalogProducts() {
        // setUp() wis de collectie; de seed draait hier handmatig (zelfde
        // effect als bij opstart van de app).
        recipeSeed.run(null);

        JsonNode root = jsonNode(get("/recipes/catalog", auth(HOUSEHOLD)));
        assertThat(root.get("totalElements").asLong())
                .isEqualTo(be.kitchensync.recipe.service.RecipeCatalog.RECIPES.size());

        // Per recept: globaal, foto-ref + hoofd-foto op de seed-key, en
        // uitsluitend ingrediënten die naar ge-seedde catalogus-producten
        // verwijzen (dus plan & boodschappen kan ze direct opnemen).
        for (be.kitchensync.recipe.service.RecipeCatalog.RecipeEntry entry :
                be.kitchensync.recipe.service.RecipeCatalog.RECIPES) {
            String id = be.kitchensync.recipe.service.RecipeCatalog.idFor(entry.slug()).toString();
            JsonNode recipe = jsonNode(get("/recipes/" + id, auth(HOUSEHOLD)));
            assertThat(recipe.get("name").asString()).isEqualTo(entry.name());
            assertThat(recipe.get("global").asBoolean()).isTrue();
            assertThat(recipe.get("portions").asInt()).isEqualTo(entry.portions());
            assertThat(recipe.get("prepMinutes").asInt()).isEqualTo(entry.prepMinutes());
            assertThat(recipe.get("cookMinutes").asInt()).isEqualTo(entry.cookMinutes());
            assertThat(recipe.get("steps")).hasSize(entry.steps().size());

            String photoRef = "files/public/recipes/" + entry.slug() + ".png";
            assertThat(recipe.get("photoRefs").get(0).get("ref").asString()).isEqualTo(photoRef);
            assertThat(recipe.get("mainPhotoRef").asString()).isEqualTo(photoRef);

            int i = 0;
            for (be.kitchensync.recipe.service.RecipeCatalog.IngredientEntry ing : entry.ingredients()) {
                JsonNode ingNode = recipe.get("ingredients").get(i++);
                assertThat(ingNode.get("productId").asString())
                        .isEqualTo(be.kitchensync.recipe.service.ProductCatalog
                                .idFor(ing.productSlug()).toString());
                assertThat(ingNode.get("quantity").asDouble()).isEqualTo(ing.quantity());
                assertThat(ingNode.get("unit").asString()).isEqualTo(ing.unit());
            }
        }

        // Idempotent: een tweede run voegt niets toe.
        recipeSeed.run(null);
        JsonNode again = jsonNode(get("/recipes/catalog", auth(HOUSEHOLD)));
        assertThat(again.get("totalElements").asLong()).isEqualTo(4);
    }

    // ── Catalogus ───────────────────────────────────────────────────────

    @Test
    void catalogListsOnlyGlobalRecipes() {
        seedGlobalRecipe("Globaal A", null);
        seedGlobalRecipe("Globaal B", null);
        createRecipe(HOUSEHOLD, "Eigen (niet in catalogus)");

        JsonNode root = jsonNode(get("/recipes/catalog", auth(HOUSEHOLD)));
        assertThat(root.get("totalElements").asLong()).isEqualTo(2);
        for (JsonNode r : root.get("content")) {
            assertThat(r.get("global").asBoolean()).isTrue();
        }

        // search-filter blijft actief in de catalogus. (Spatie als `+`:
        // de test-client (RestTemplate) encodeert `%20` niet betrouwbaar,
        // `+` wél — zelfde decode-uitkomst server-zijde.)
        JsonNode searched = jsonNode(get("/recipes/catalog?search=globaal+b", auth(HOUSEHOLD)));
        assertThat(searched.get("totalElements").asLong()).isEqualTo(1);
        assertThat(searched.get("content").get(0).get("name").asString()).isEqualTo("Globaal B");
    }

    @Test
    void catalogWorksWithoutHouseholdHeader() {
        seedGlobalRecipe("Globaal A", null);
        JsonNode root = jsonNode(get("/recipes/catalog", authNoHousehold(USER)));
        assertThat(root.get("totalElements").asLong()).isEqualTo(1);
    }

    @Test
    void catalogCategoryFilterReturnsOnlyThatCategory() {
        seedGlobalRecipeWithCategory("Hoofdgerecht uit de seed", "hoofdmaaltijd");
        seedGlobalRecipeWithCategory("Zomerse melkshake", "drank");
        seedGlobalRecipe("Ongecategoriseerd globaal", null);

        JsonNode root = jsonNode(get("/recipes/catalog?category=drank", auth(HOUSEHOLD)));
        assertThat(root.get("totalElements").asLong()).isEqualTo(1);
        assertThat(root.get("content").get(0).get("name").asString()).isEqualTo("Zomerse melkshake");
    }

    @Test
    void catalogWithUnknownCategoryReturns400() {
        JsonNode root = jsonNode(get("/recipes/catalog?category=vliegtuig", auth(HOUSEHOLD)));
        assertThat(root.get("code").asString()).isEqualTo("VALIDATION_ERROR");
        assertThat(root.get("details").hasNonNull("category")).isTrue();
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

    private String createRecipe(String household, String name) {
        HttpHeaders h = auth(household);
        h.setContentType(MediaType.APPLICATION_JSON);
        String responseBody = exchange("/recipes", HttpMethod.POST,
                new HttpEntity<>("{\"name\":\"" + name + "\",\"portions\":2}", h)).getBody();
        return jsonNode(responseBody).get("id").asString();
    }

    private String createRecipeWithCategory(String household, String name, String category) {
        HttpHeaders h = auth(household);
        h.setContentType(MediaType.APPLICATION_JSON);
        String responseBody = exchange("/recipes", HttpMethod.POST,
                new HttpEntity<>("{\"name\":\"" + name + "\",\"portions\":2,\"category\":\""
                        + category + "\"}", h)).getBody();
        return jsonNode(responseBody).get("id").asString();
    }

    /** Zet een <b>globaal</b> recept met categorie rechtstreeks in Mongo (geén API-call). */
    private String seedGlobalRecipeWithCategory(String name, String category) {
        Recipe r = new Recipe();
        r.setId(java.util.UUID.randomUUID().toString());
        r.setHouseholdId(null);
        r.setName(name);
        r.setCategory(category);
        r.setSteps(java.util.List.of("Stap 1."));
        r.setPortions(2);
        Instant now = Instant.now();
        r.setCreatedAt(now);
        r.setUpdatedAt(now);
        mongo.save(r);
        return r.getId();
    }

    /** Zet een <b>globaal</b> recept rechtstreeks in Mongo (geén API-call). */
    private String seedGlobalRecipe(String name, String photoRef) {
        Recipe r = new Recipe();
        r.setId(java.util.UUID.randomUUID().toString());
        r.setHouseholdId(null);
        r.setName(name);
        if (photoRef != null) {
            r.setPhotoRefs(java.util.List.of(new Recipe.PhotoRef(photoRef, Instant.now())));
            r.setMainPhotoRef(photoRef);
        }
        Recipe.Ingredient ing = new Recipe.Ingredient();
        ing.setProductId("p-global");
        ing.setQuantity(1);
        ing.setUnit("gram");
        r.setIngredients(java.util.List.of(ing));
        r.setSteps(java.util.List.of("Stap 1."));
        r.setPortions(2);
        Instant now = Instant.now();
        r.setCreatedAt(now);
        r.setUpdatedAt(now);
        mongo.save(r);
        return r.getId();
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

    private org.springframework.http.ResponseEntity<String> exchange(String path, HttpMethod method,
                                                                      HttpEntity<?> entity) {
        return rest.exchange("http://localhost:" + port + path, method, entity, String.class);
    }
}
