package be.kitchensync.planning;

import be.kitchensync.planning.repository.DayPresenceRepository;
import be.kitchensync.planning.repository.MealRepository;
import be.kitchensync.planning.repository.ShoppingListRepository;
import be.kitchensync.planning.testsupport.FakeAuthAndRecipeServers;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.ResponseEntity;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.web.client.RestTemplate;
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Integratie (Testcontainers, echte Postgres) voor API.md §5 v0.1.33:
 * weekoverzicht, maaltijden-CRUD, aanwezigheid, suggestions (picker),
 * het deterministische weekmenu (+ apply), de interne endpoints en
 * de tenancy/anti-lek regels. De auth- en recipe-services zijn fake
 * (canned JSON, {@link FakeAuthAndRecipeServers}).
 *
 * <p>Huishouden h-1: Tom (gluten, avoid pesto, jarig 12-06) + Sara
 * (jarig 10-06) + Finn (noten). Week = 2026-06-08 … 2026-06-14.
 */
@Testcontainers
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class PlanningIntegrationTest {

    @Container
    static final PostgreSQLContainer<?> POSTGRES =
            new PostgreSQLContainer<>("postgres:16").withDatabaseName("planningdb");

    @DynamicPropertySource
    static void overrideProps(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", POSTGRES::getJdbcUrl);
        registry.add("spring.datasource.username", POSTGRES::getUsername);
        registry.add("spring.datasource.password", POSTGRES::getPassword);
        registry.add("planning.auth.base-url",
                () -> "http://127.0.0.1:" + FakeAuthAndRecipeServers.AUTH_PORT);
        registry.add("planning.recipe.base-url",
                () -> "http://127.0.0.1:" + FakeAuthAndRecipeServers.RECIPE_PORT);
        registry.add("planning.stock.base-url",
                () -> "http://127.0.0.1:" + FakeAuthAndRecipeServers.STOCK_PORT);
    }

    private static final String WEEK = "2026-06-08"; // maandag

    /**
     * Schrijf-endpoints (meal-CRUD + apply) wijzen het verleden af (v0.1.38),
     * dus die testen dateren relatief op vandaag; lees-endpoints mogen vaste
     * (verlopen) dates houden — die blijven alleen-lezen leesbaar.
     */
    private static final java.time.LocalDate TODAY = java.time.LocalDate.now();

    private static String day(long offset) {
        return TODAY.plusDays(offset).toString();
    }

    @LocalServerPort
    int port;

    @Autowired
    ObjectMapper json;

    @Autowired
    MealRepository meals;

    @Autowired
    DayPresenceRepository presence;

    @Autowired
    ShoppingListRepository shoppingItems;

    RestTemplate rest;

    @BeforeEach
    void setUp() {
        // RestTemplate zonder fout-throwen: we claimen zelf de statuscodes.
        rest = new RestTemplate(
                new org.springframework.http.client.HttpComponentsClientHttpRequestFactory());
        rest.setErrorHandler(new org.springframework.web.client.ResponseErrorHandler() {
            @Override
            public boolean hasError(org.springframework.http.client.ClientHttpResponse response) {
                return false;
            }
        });
        meals.deleteAll();
        presence.deleteAll();
        shoppingItems.deleteAll();
    }

    private String url(String path) {
        return "http://localhost:" + port + path;
    }

    private HttpHeaders tenant(String userId, String householdId) {
        HttpHeaders h = new HttpHeaders();
        h.setContentType(org.springframework.http.MediaType.APPLICATION_JSON);
        h.set("X-User-Id", userId);
        h.set("X-Household-Id", householdId);
        return h;
    }

    private JsonNode getJson(String url, HttpHeaders headers) throws Exception {
        // exchange + HttpEntity: getForEntity(url, Class, HttpHeaders) zou de
        // headers als uriVariables interpreteren (HttpHeaders is een
        // MultiValueMap) en ze níét als request-headers sturen.
        return json.readTree(rest.exchange(url, HttpMethod.GET,
                new HttpEntity<>(headers), String.class).getBody());
    }

    private ResponseEntity<String> call(HttpMethod method, String path,
                                        Object body, HttpHeaders headers) {
        return rest.exchange(url(path), method, new HttpEntity<>(body, headers), String.class);
    }

    // ── Weekmenu-voorstel (POST /planning/week-menu) ─────────────────

    @Test
    void weekMenuIsVeiligGerangschiktMetVerjaardagsdesserts() throws Exception {
        ResponseEntity<String> res = call(HttpMethod.POST, "/planning/week-menu",
                Map.of("from", WEEK), tenant("u-1", "h-1"));
        assertThat(res.getStatusCode().value()).isEqualTo(200);
        JsonNode p = json.readTree(res.getBody());

        // Strikte filter over alle profielen: r-pesto (gluten/avoid) en
        // r-noten (noten) uit; r-kip, r-veggie, r-taart, r-soep veilig.
        assertThat(p.path("safeCount").asLong()).isEqualTo(4);
        assertThat(p.path("excludedCount").asLong()).isEqualTo(2);
        assertThat(p.path("days").size()).isEqualTo(7);

        for (int i = 0; i < 7; i++) {
            JsonNode day = p.path("days").get(i);
            assertThat(day.path("date").asString())
                    .isEqualTo(String.format("2026-06-%02d", 8 + i));
            // Strikte filter: alleen veilige recepten, nooit r-pesto/r-noten
            // en nooit het dessert als hoofdgerecht.
            assertThat(day.path("main").path("recipeId").asString())
                    .isIn("r-kip", "r-veggie", "r-soep");
            // Dessert uitsluitend op verjaardagsdagen (06-10 Sara, 06-12 Tom).
            boolean isBirthday = (i == 2 || i == 4);
            if (isBirthday) {
                assertThat(day.path("dessert").path("recipeId").asString()).isEqualTo("r-taart");
            } else {
                assertThat(day.path("dessert").isNull()).isTrue();
            }
        }

        // Exacte (deterministische) sequentie — de variëteit-penalty (3)
        // dwingt wisseling, ties breken op naam ("Kippensoep" < "Veggie-pan"):
        //  08 r-kip   3.7 (gewoon: (1+5+5)/3)
        //  09 r-veggie 3.0 (kip al 1× beboet)
        //  10 r-kip   4.0 = Sara jarig ×2: (1+10+5)/4
        //  11 r-soep   — kip 2× beboet, tie met veggie → naam
        //  12 r-veggie 3.5 = Tom jarig ×2: (10+2+2)/4
        //  13 r-kip   3.7
        //  14 r-soep   — tie met veggie → naam
        String[] expectedMains = {"r-kip", "r-veggie", "r-kip", "r-soep", "r-veggie", "r-kip", "r-soep"};
        Double[] expectedScores = {3.7, 3.0, 4.0, null, 3.5, 3.7, null};
        for (int i = 0; i < 7; i++) {
            JsonNode main = p.path("days").get(i).path("main");
            assertThat(main.path("recipeId").asString()).isEqualTo(expectedMains[i]);
            if (expectedScores[i] == null) {
                assertThat(main.path("score").isNull()).isTrue();
            } else {
                assertThat(main.path("score").asDouble()).isEqualTo(expectedScores[i]);
            }
        }

        // Verjaardagen: Sara (10-06) en Tom (12-06); beiden aanwezig.
        assertThat(p.path("days").get(2).path("birthday").get(0).asString()).isEqualTo("u-2");
        assertThat(p.path("days").get(2).path("birthdayAbsent").asBoolean()).isFalse();
        assertThat(p.path("days").get(4).path("birthday").get(0).asString()).isEqualTo("u-1");
        assertThat(p.path("days").get(4).path("birthdayAbsent").asBoolean()).isFalse();
        // Niet-controleerbaar ingrediënt → warning bij r-veggie, níét bij r-kip.
        for (int i = 0; i < 7; i++) {
            JsonNode main = p.path("days").get(i).path("main");
            if ("r-veggie".equals(main.path("recipeId").asString())) {
                assertThat(main.path("warnings").size()).isEqualTo(1);
                assertThat(main.path("warnings").get(0).asString()).contains("niet controleerbaar");
            } else {
                assertThat(main.path("warnings").size()).isZero();
            }
        }

        // Determinisme: hetzelfde voorstel, twee keer.
        ResponseEntity<String> again = call(HttpMethod.POST, "/planning/week-menu",
                Map.of("from", WEEK), tenant("u-1", "h-1"));
        assertThat(json.readTree(again.getBody()).path("days").toString())
                .isEqualTo(p.path("days").toString());
    }

    @Test
    void jarigeWeegtDubbelInDePicker() throws Exception {
        // 08-06 (geen jarige): r-kip (1+5+5)/3 = 3.7 > r-veggie (5+2+2)/3 = 3.0.
        JsonNode normal = getJson(url("/planning/suggestions?date=2026-06-08&type=MAIN"),
                tenant("u-1", "h-1"));
        assertThat(normal.get(0).path("recipeId").asString()).isEqualTo("r-kip");
        assertThat(normal.get(0).path("score").asDouble()).isEqualTo(3.7);
        assertThat(normal.get(1).path("recipeId").asString()).isEqualTo("r-veggie");
        assertThat(normal.get(1).path("score").asDouble()).isEqualTo(3.0);

        // 12-06 (Tom jarig ×2): r-veggie (10+2+2)/4 = 3.5 > r-kip (2+5+5)/4 = 3.0 —
        // de rangschikking is omgedraaid.
        JsonNode birthday = getJson(url("/planning/suggestions?date=2026-06-12&type=MAIN"),
                tenant("u-1", "h-1"));
        assertThat(birthday.get(0).path("recipeId").asString()).isEqualTo("r-veggie");
        assertThat(birthday.get(0).path("score").asDouble()).isEqualTo(3.5);
        assertThat(birthday.get(1).path("recipeId").asString()).isEqualTo("r-kip");
        assertThat(birthday.get(1).path("score").asDouble()).isEqualTo(3.0);
    }

    @Test
    void afwezigeProfielOpentVeiligheidsruimte() throws Exception {
        // Finn (noten) afwezig op 09-06 → de noten-stoofpot wordt veilig.
        call(HttpMethod.PATCH, "/planning/presence/2026-06-09",
                Map.of("absentProfileIds", List.of("c-1")), tenant("u-1", "h-1"));

        JsonNode s = getJson(url("/planning/suggestions?date=2026-06-09&type=MAIN"),
                tenant("u-1", "h-1"));
        List<String> ids = s.findValues("recipeId").stream()
                .map(JsonNode::asString).toList();
        assertThat(ids).contains("r-noten");
        // r-pesto blijft uit: Tom (aanwezig) vermijdt pesto en is glutengevoelig.
        assertThat(ids).doesNotContain("r-pesto");
        // Finn afwezig: r-veggie (5+2)/2 = 3.5 > r-kip (1+5)/2 = 3.0; de
        // twee ongerateerde (r-soep, r-noten) volgen op naam (K < N).
        assertThat(ids).containsExactly("r-veggie", "r-kip", "r-soep", "r-noten");
    }

    @Test
    void jarigeAfwezigKrijgtBirthdayAbsentVlag() throws Exception {
        call(HttpMethod.PATCH, "/planning/presence/2026-06-12",
                Map.of("absentProfileIds", List.of("u-1")), tenant("u-1", "h-1"));

        ResponseEntity<String> res = call(HttpMethod.POST, "/planning/week-menu",
                Map.of("from", WEEK), tenant("u-1", "h-1"));
        JsonNode day = json.readTree(res.getBody()).path("days").get(4);

        assertThat(day.path("birthday").get(0).asString()).isEqualTo("u-1");
        assertThat(day.path("birthdayAbsent").asBoolean()).isTrue();
        // De server stelt het dessert <b>toch</b> voor (veilig voor Sara+Finn):
        // de app vraagt dan "alsnog een dessert?".
        assertThat(day.path("dessert").path("recipeId").asString()).isEqualTo("r-taart");
        // De main is veilig voor de <b>aanwezigen</b> — Tom afwezig, dus ook
        // r-pesto (gluten) is weer een optie.
        assertThat(day.path("main").path("recipeId").asString())
                .isIn("r-kip", "r-veggie", "r-soep", "r-pesto");

        // De ×2-regel geldt NIET (jarige afwezig): Tom's lage r-kip-score (1)
        // telt niet meer mee → r-kip (5+5)/2 = 5.0 staat bovenaan. Met Tom
        // aanwezig was hij 3.0 (tweede) — de afwezigheid verandert dus de
        // weging, niet alleen de veiligheidsfilter.
        JsonNode s = getJson(url("/planning/suggestions?date=2026-06-12&type=MAIN"),
                tenant("u-1", "h-1"));
        assertThat(s.get(0).path("recipeId").asString()).isEqualTo("r-kip");
        assertThat(s.get(0).path("score").asDouble()).isEqualTo(5.0);
    }

    @Test
    void zonderKandidatenIsMainElkeDagNullMetWarning() throws Exception {
        ResponseEntity<String> res = call(HttpMethod.POST, "/planning/week-menu",
                Map.of("from", WEEK), tenant("u-7", "h-3"));
        assertThat(res.getStatusCode().value()).isEqualTo(200);
        JsonNode p = json.readTree(res.getBody());
        assertThat(p.path("safeCount").asLong()).isZero();
        assertThat(p.path("excludedCount").asLong()).isZero();
        for (int i = 0; i < 7; i++) {
            JsonNode day = p.path("days").get(i);
            assertThat(day.path("main").isNull()).isTrue();
            assertThat(day.path("dessert").isNull()).isTrue();
            assertThat(day.path("warnings").size()).isEqualTo(1);
        }
    }

    @Test
    void alleenNietControleerbaarReceptBlijftOver() throws Exception {
        // Mia vermijdt alle catalogus-producten → alleen r-veggie (customName).
        ResponseEntity<String> res = call(HttpMethod.POST, "/planning/week-menu",
                Map.of("from", WEEK), tenant("u-9", "h-2"));
        JsonNode p = json.readTree(res.getBody());
        assertThat(p.path("safeCount").asLong()).isEqualTo(1);
        assertThat(p.path("excludedCount").asLong()).isEqualTo(5);
        for (int i = 0; i < 7; i++) {
            JsonNode main = p.path("days").get(i).path("main");
            assertThat(main.path("recipeId").asString()).isEqualTo("r-veggie");
            assertThat(main.path("score").isNull()).isTrue();
            assertThat(main.path("warnings").size()).isEqualTo(1);
        }
    }

    // ── Apply (POST /planning/week-menu/apply) ────────────────────────

    @Test
    void applyVervangtHetVensterAtoom() throws Exception {
        HttpHeaders h = tenant("u-1", "h-1");

        // Venster start vandaag (v0.1.38: verleden is alleen-lezen).
        ResponseEntity<String> first = call(HttpMethod.POST, "/planning/week-menu/apply",
                Map.of("from", day(0), "days", List.of(
                        Map.of("date", day(0), "recipeId", "r-kip", "type", "MAIN"),
                        Map.of("date", day(0), "recipeId", "r-taart", "type", "DESSERT"),
                        Map.of("date", day(4), "recipeId", "r-veggie", "type", "MAIN"))),
                h);
        assertThat(first.getStatusCode().value()).isEqualTo(200);
        JsonNode f = json.readTree(first.getBody());
        assertThat(f.path("meals").size()).isEqualTo(3);
        // Gesorteer op datum, dan type: DESSERT sorteer vóór MAIN.
        assertThat(f.path("meals").get(0).path("recipeSnapshotName").asString())
                .isEqualTo("Verjaardagstaart");
        assertThat(f.path("meals").get(1).path("recipeSnapshotName").asString())
                .isEqualTo("Gedempte kippendijen");

        // Weekoverzicht toont het geplande (verjaardag-display wordt
        // apart getest door weekToontAanwezigheidEnVerjaardag).
        JsonNode week = getJson(url("/planning/week?from=" + day(0)), h);
        JsonNode d1 = week.path("days").get(0);
        assertThat(d1.path("main").path("recipeId").asString()).isEqualTo("r-kip");
        assertThat(d1.path("dessert").path("recipeId").asString()).isEqualTo("r-taart");
        JsonNode d5 = week.path("days").get(4);
        assertThat(d5.path("main").path("recipeId").asString()).isEqualTo("r-veggie");

        // Her-apply: het venster wordt VERVANGEN door 1 maaltijd.
        ResponseEntity<String> second = call(HttpMethod.POST, "/planning/week-menu/apply",
                Map.of("from", day(0), "days", List.of(
                        Map.of("date", day(2), "recipeId", "r-soep", "type", "MAIN"))),
                h);
        assertThat(second.getStatusCode().value()).isEqualTo(200);
        assertThat(json.readTree(second.getBody()).path("meals").size()).isEqualTo(1);
        week = getJson(url("/planning/week?from=" + day(0)), h);
        assertThat(week.path("days").get(0).path("main").isNull()).isTrue();
        assertThat(week.path("days").get(2).path("main").path("recipeId").asString())
                .isEqualTo("r-soep");
    }

    @Test
    void applyMetOnbekendReceptWijzigtNiets() throws Exception {
        HttpHeaders h = tenant("u-1", "h-1");
        call(HttpMethod.POST, "/planning/week-menu/apply",
                Map.of("from", day(0), "days", List.of(
                        Map.of("date", day(0), "recipeId", "r-kip", "type", "MAIN"))),
                h);

        // r-geen bestaat niet → 404 vóór het verwijderen.
        ResponseEntity<String> bad = call(HttpMethod.POST, "/planning/week-menu/apply",
                Map.of("from", day(0), "days", List.of(
                        Map.of("date", day(4), "recipeId", "r-geen", "type", "MAIN"))),
                h);
        assertThat(bad.getStatusCode().value()).isEqualTo(404);
        assertThat(json.readTree(bad.getBody()).path("code").asString())
                .isEqualTo("RESOURCE_NOT_FOUND");

        // De bestaande maaltijd staat nog.
        JsonNode week = getJson(url("/planning/week?from=" + day(0)), h);
        assertThat(week.path("days").get(0).path("main").path("recipeId").asString())
                .isEqualTo("r-kip");
    }

    @Test
    void applyWeigertBuitenVensterEnDubbelTypePerDag() throws Exception {
        HttpHeaders h = tenant("u-1", "h-1");

        // "Buiten venster" = na het 7-dagen-venster (day(0)..day(6)).
        ResponseEntity<String> outside = call(HttpMethod.POST, "/planning/week-menu/apply",
                Map.of("from", day(0), "days", List.of(
                        Map.of("date", day(7), "recipeId", "r-kip", "type", "MAIN"))),
                h);
        assertThat(outside.getStatusCode().value()).isEqualTo(400);
        assertThat(json.readTree(outside.getBody()).path("code").asString())
                .isEqualTo("VALIDATION_ERROR");

        ResponseEntity<String> dup = call(HttpMethod.POST, "/planning/week-menu/apply",
                Map.of("from", day(0), "days", List.of(
                        Map.of("date", day(0), "recipeId", "r-kip", "type", "MAIN"),
                        Map.of("date", day(0), "recipeId", "r-soep", "type", "MAIN"))),
                h);
        assertThat(dup.getStatusCode().value()).isEqualTo(409);
        assertThat(json.readTree(dup.getBody()).path("code").asString()).isEqualTo("CONFLICT");
    }

    // ── Maaltijden-CRUD (POST/PATCH/DELETE /planning/meals) ──────────

    @Test
    void mealsCrudMetTenancyEnConflict() throws Exception {
        HttpHeaders h = tenant("u-1", "h-1");

        ResponseEntity<String> created = call(HttpMethod.POST, "/planning/meals",
                Map.of("date", day(2), "recipeId", "r-kip", "type", "MAIN"), h);
        assertThat(created.getStatusCode().value()).isEqualTo(200);
        JsonNode m = json.readTree(created.getBody());
        String id = m.path("id").asString();
        assertThat(m.path("recipeSnapshotName").asString()).isEqualTo("Gedempte kippendijen");
        assertThat(m.path("type").asString()).isEqualTo("MAIN");

        // Dubbel (zelfde dag + type) → 409.
        ResponseEntity<String> dup = call(HttpMethod.POST, "/planning/meals",
                Map.of("date", day(2), "recipeId", "r-soep", "type", "MAIN"), h);
        assertThat(dup.getStatusCode().value()).isEqualTo(409);
        assertThat(json.readTree(dup.getBody()).path("code").asString()).isEqualTo("CONFLICT");
        // Dessert mag wél dezelfde dag.
        ResponseEntity<String> dessert = call(HttpMethod.POST, "/planning/meals",
                Map.of("date", day(2), "recipeId", "r-taart", "type", "DESSERT"), h);
        assertThat(dessert.getStatusCode().value()).isEqualTo(200);

        // Onbekend recept → 404.
        ResponseEntity<String> bad = call(HttpMethod.POST, "/planning/meals",
                Map.of("date", day(3), "recipeId", "r-geen", "type", "MAIN"), h);
        assertThat(bad.getStatusCode().value()).isEqualTo(404);

        // PATCH: dag verplaatsen, recept wijzigen (snapshot-update).
        ResponseEntity<String> patched = call(HttpMethod.PATCH, "/planning/meals/" + id,
                Map.of("date", day(3), "recipeId", "r-taart"), h);
        assertThat(patched.getStatusCode().value()).isEqualTo(200);
        JsonNode p = json.readTree(patched.getBody());
        assertThat(p.path("date").asString()).isEqualTo(day(3));
        assertThat(p.path("recipeId").asString()).isEqualTo("r-taart");
        assertThat(p.path("recipeSnapshotName").asString()).isEqualTo("Verjaardagstaart");

        // Cross-tenant: h-2 ziet h-1's maaltijd niet (404, geen 403).
        HttpHeaders h2 = tenant("u-9", "h-2");
        assertThat(call(HttpMethod.PATCH, "/planning/meals/" + id,
                Map.of("recipeId", "r-veggie"), h2).getStatusCode().value()).isEqualTo(404);
        assertThat(call(HttpMethod.DELETE, "/planning/meals/" + id,
                null, h2).getStatusCode().value()).isEqualTo(404);

        // Eigen tenant: DELETE → 204; nogmaals → 404.
        assertThat(call(HttpMethod.DELETE, "/planning/meals/" + id, null, h)
                .getStatusCode().value()).isEqualTo(204);
        assertThat(call(HttpMethod.DELETE, "/planning/meals/" + id, null, h)
                .getStatusCode().value()).isEqualTo(404);
    }

    // ── Verleden is alleen-lezen (v0.1.38) ────────────────────────────

    @Test
    void plannenInHetVerledenIsVerboden() {
        ResponseEntity<String> res = call(HttpMethod.POST, "/planning/meals",
                Map.of("date", day(-1), "recipeId", "r-kip", "type", "MAIN"),
                tenant("u-1", "h-1"));
        assertThat(res.getStatusCode().value()).isEqualTo(400);
        JsonNode body = json.readTree(res.getBody());
        assertThat(body.path("code").asString()).isEqualTo("VALIDATION_ERROR");
        assertThat(body.path("message").asString()).contains("alleen-lezen");
        // Niets is aangemaakt.
        assertThat(meals.count()).isZero();
    }

    @Test
    void verhuisdVerledenMaaltijdKanNietGewijzigdOfVerwijderdWorden() {
        HttpHeaders h = tenant("u-1", "h-1");
        // Bestaande (historische) maaltijd rechtstreeks in de repo — die
        // is vóór v0.1.38 gepland.
        be.kitchensync.planning.domain.Meal past =
                new be.kitchensync.planning.domain.Meal("m-past", "h-1", TODAY.minusDays(3),
                        "r-kip", "Gedempte kippendijen",
                        be.kitchensync.planning.domain.MealType.MAIN);
        meals.save(past);

        // PATCH → 400, ook al is het doelverleden een bestaande dag.
        ResponseEntity<String> patch = call(HttpMethod.PATCH, "/planning/meals/m-past",
                Map.of("recipeId", "r-soep"), h);
        assertThat(patch.getStatusCode().value()).isEqualTo(400);
        assertThat(json.readTree(patch.getBody()).path("code").asString())
                .isEqualTo("VALIDATION_ERROR");
        // Recept is ongewijzigd gebleven.
        assertThat(meals.findById("m-past").orElseThrow().getRecipeId()).isEqualTo("r-kip");

        // DELETE → 400; de rij staat er nog.
        ResponseEntity<String> del = call(HttpMethod.DELETE, "/planning/meals/m-past",
                null, h);
        assertThat(del.getStatusCode().value()).isEqualTo(400);
        assertThat(json.readTree(del.getBody()).path("code").asString())
                .isEqualTo("VALIDATION_ERROR");
        assertThat(meals.count()).isEqualTo(1);
    }

    @Test
    void applyOpVerledenVensterIsVerboden() {
        ResponseEntity<String> res = call(HttpMethod.POST, "/planning/week-menu/apply",
                Map.of("from", day(-7), "days", List.of(
                        Map.of("date", day(-5), "recipeId", "r-kip", "type", "MAIN"))),
                tenant("u-1", "h-1"));
        assertThat(res.getStatusCode().value()).isEqualTo(400);
        assertThat(json.readTree(res.getBody()).path("code").asString())
                .isEqualTo("VALIDATION_ERROR");
        assertThat(json.readTree(res.getBody()).path("message").asString())
                .contains("alleen-lezen");
        assertThat(meals.count()).isZero();
    }

    @Test
    void leesendpointsBlijkenWerkenOpVerleden() throws Exception {
        // Een historische maaltijd blijft wél leesbaar via het weekoverzicht.
        be.kitchensync.planning.domain.Meal past =
                new be.kitchensync.planning.domain.Meal("m-lees", "h-1", TODAY.minusDays(1),
                        "r-kip", "Gedempte kippendijen",
                        be.kitchensync.planning.domain.MealType.MAIN);
        meals.save(past);
        HttpHeaders h = tenant("u-1", "h-1");

        JsonNode week = getJson(url("/planning/week?from=" + day(-1)), h);
        assertThat(week.path("days").get(0).path("main").path("recipeId").asString())
                .isEqualTo("r-kip");
    }

    // ── Aanwezigheid (GET/PATCH /planning/presence) ──────────────────

    @Test
    void presenceBewaarEnVervangPerDag() throws Exception {
        HttpHeaders h = tenant("u-1", "h-1");

        ResponseEntity<String> set = call(HttpMethod.PATCH, "/planning/presence/2026-06-22",
                Map.of("absentProfileIds", List.of("c-1", "u-2")), h);
        assertThat(set.getStatusCode().value()).isEqualTo(200);
        JsonNode s = json.readTree(set.getBody());
        assertThat(s.path("date").asString()).isEqualTo("2026-06-22");
        assertThat(s.path("absent").size()).isEqualTo(2);

        // Window-lezen: dagen zonder rij hebben een lege absent-lijst.
        JsonNode window = getJson(
                url("/planning/presence?from=2026-06-21&to=2026-06-23"), h);
        assertThat(window.size()).isEqualTo(3);
        assertThat(window.get(0).path("absent").size()).isZero();
        assertThat(window.get(1).path("absent").size()).isEqualTo(2);
        assertThat(window.get(2).path("absent").size()).isZero();

        // Volledige vervanging met [] = iedereen aanwezig.
        call(HttpMethod.PATCH, "/planning/presence/2026-06-22",
                Map.of("absentProfileIds", List.of()), h);
        window = getJson(url("/planning/presence?from=2026-06-22&to=2026-06-22"), h);
        assertThat(window.get(0).path("absent").size()).isZero();

        // Onbekend profiel → 404.
        ResponseEntity<String> bad = call(HttpMethod.PATCH, "/planning/presence/2026-06-22",
                Map.of("absentProfileIds", List.of("u-x")), h);
        assertThat(bad.getStatusCode().value()).isEqualTo(404);
        assertThat(json.readTree(bad.getBody()).path("code").asString())
                .isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void weekToontAanwezigheidEnVerjaardag() throws Exception {
        HttpHeaders h = tenant("u-1", "h-1");
        call(HttpMethod.PATCH, "/planning/presence/2026-06-12",
                Map.of("absentProfileIds", List.of("u-1")), h);

        JsonNode week = getJson(url("/planning/week?from=" + WEEK), h);
        JsonNode d5 = week.path("days").get(4);
        assertThat(d5.path("absent").size()).isEqualTo(1);
        assertThat(d5.path("absent").get(0).asString()).isEqualTo("u-1");
        assertThat(d5.path("present").size()).isEqualTo(2);
        assertThat(d5.path("present").get(0).asString()).isIn("u-2", "c-1");
        assertThat(d5.path("birthday").get(0).asString()).isEqualTo("u-1");
        assertThat(d5.path("birthdayAbsent").asBoolean()).isTrue();
    }

    // ── Tenancy / auth-regels ─────────────────────────────────────────

    @Test
    void ontbrekendeHouseholdHeaderGeeft401() {
        HttpHeaders h = new HttpHeaders();
        h.set("X-User-Id", "u-1");
        ResponseEntity<String> res = rest.exchange(url("/planning/week?from=" + WEEK),
                HttpMethod.GET, new HttpEntity<>(h), String.class);
        assertThat(res.getStatusCode().value()).isEqualTo(401);
        assertThat(json.readTree(res.getBody()).path("code").asString())
                .isEqualTo("UNAUTHENTICATED");
    }

    @Test
    void onbekendHuishoudenIs404Niet502() throws Exception {
        // De auth-service antwoordt 404 (geen lid) → planning doorgeven als
        // 404 RESOURCE_NOT_FOUND (anti-lek), nooit 502.
        ResponseEntity<String> res = call(HttpMethod.GET, "/planning/week?from=" + WEEK,
                null, tenant("u-1", "h-x"));
        assertThat(res.getStatusCode().value()).isEqualTo(404);
        assertThat(json.readTree(res.getBody()).path("code").asString())
                .isEqualTo("RESOURCE_NOT_FOUND");
    }

    // ── Interne endpoints ─────────────────────────────────────────────

    @Test
    void interneWeekMenuLeverVeiligeKandidatenlijsten() throws Exception {
        HttpHeaders h = tenant("u-1", "h-1");
        ResponseEntity<String> res = call(HttpMethod.POST, "/internal/week-menu",
                Map.of("from", WEEK), h);
        assertThat(res.getStatusCode().value()).isEqualTo(200);
        JsonNode p = json.readTree(res.getBody());
        assertThat(p.path("days").size()).isEqualTo(7);

        // Dag 1: r-pesto en r-noten zijn UIT de lijst (strikte filter).
        JsonNode d1 = p.path("days").get(0);
        List<String> mainIds = d1.path("main").findValues("recipeId").stream()
                .map(JsonNode::asString).toList();
        assertThat(mainIds).containsExactlyInAnyOrder("r-kip", "r-veggie", "r-soep");
        List<String> dessertIds = d1.path("dessert").findValues("recipeId").stream()
                .map(JsonNode::asString).toList();
        assertThat(dessertIds).containsExactly("r-taart");

        // Verjaardagsdag (12-06): r-veggie boven r-kip (×2 op u-1's ratings).
        JsonNode d5 = p.path("days").get(4);
        assertThat(d5.path("main").get(0).path("recipeId").asString()).isEqualTo("r-veggie");
        assertThat(d5.path("main").get(1).path("recipeId").asString()).isEqualTo("r-kip");
        assertThat(d5.path("birthday").get(0).asString()).isEqualTo("u-1");
    }

    @Test
    void interneCascadeVerwijdertMaaltijdenAanwezigheidEnBoodschappen() throws Exception {
        HttpHeaders h = tenant("u-1", "h-1");
        call(HttpMethod.POST, "/planning/meals",
                Map.of("date", day(2), "recipeId", "r-kip", "type", "MAIN"), h);
        call(HttpMethod.PATCH, "/planning/presence/" + day(2),
                Map.of("absentProfileIds", List.of("c-1")), h);
        call(HttpMethod.POST, "/planning/shoppinglist",
                Map.of("name", "Melk"), h);
        assertThat(meals.count()).isEqualTo(1);
        assertThat(presence.count()).isEqualTo(1);
        assertThat(shoppingItems.count()).isEqualTo(1);

        HttpHeaders internal = new HttpHeaders();
        internal.set("X-User-Id", "auth-service");
        ResponseEntity<String> res = rest.exchange(
                url("/internal/households/h-1"), HttpMethod.DELETE,
                new HttpEntity<>(internal), String.class);
        assertThat(res.getStatusCode().value()).isEqualTo(204);
        assertThat(meals.count()).isZero();
        assertThat(presence.count()).isZero();
        assertThat(shoppingItems.count()).isZero();
    }

    // ── Boodschappenlijst (v0.1.34) ───────────────────────────────────

    @Test
    void boodschappenCrudMetTenancyEnVinken() throws Exception {
        HttpHeaders h = tenant("u-1", "h-1");

        // POST → 201 + item (checked=false, addedBy = aanroeper).
        ResponseEntity<String> created = call(HttpMethod.POST, "/planning/shoppinglist",
                Map.of("name", "Melk", "quantity", 2.0, "unit", "liter"), h);
        assertThat(created.getStatusCode().value()).isEqualTo(201);
        JsonNode item = json.readTree(created.getBody());
        String id = item.path("id").asString();
        assertThat(item.path("name").asString()).isEqualTo("Melk");
        assertThat(item.path("quantity").asDouble()).isEqualTo(2.0);
        assertThat(item.path("checked").asBoolean()).isFalse();
        assertThat(item.path("checkedBy").isNull()).isTrue();
        assertThat(item.path("addedBy").asString()).isEqualTo("u-1");

        // GET: de volledige lijst.
        JsonNode list = getJson(url("/planning/shoppinglist"), h);
        assertThat(list.path("items").size()).isEqualTo(1);
        assertThat(list.path("items").get(0).path("id").asString()).isEqualTo(id);

        // PATCH vinken → checkedBy = de aanroeper.
        JsonNode patched = json.readTree(call(HttpMethod.PATCH, "/planning/shoppinglist/" + id,
                Map.of("checked", true), h).getBody());
        assertThat(patched.path("checked").asBoolean()).isTrue();
        assertThat(patched.path("checkedBy").asString()).isEqualTo("u-1");

        // Andere lid ontvinkt → checkedBy wordt null.
        JsonNode unchecked = json.readTree(call(
                HttpMethod.PATCH, "/planning/shoppinglist/" + id,
                Map.of("checked", false), tenant("u-2", "h-1")).getBody());
        assertThat(unchecked.path("checked").asBoolean()).isFalse();
        assertThat(unchecked.path("checkedBy").isNull()).isTrue();

        // Cross-tenant = 404 (géén 403), ook voor DELETE.
        HttpHeaders h2 = tenant("u-9", "h-2");
        assertThat(call(HttpMethod.PATCH, "/planning/shoppinglist/" + id,
                Map.of("checked", true), h2).getStatusCode().value()).isEqualTo(404);
        assertThat(call(HttpMethod.DELETE, "/planning/shoppinglist/" + id,
                null, h2).getStatusCode().value()).isEqualTo(404);
        // h-2's eigen lijst is leeg (géén lek van h-1's item).
        assertThat(getJson(url("/planning/shoppinglist"), h2).path("items").size()).isZero();

        // Eigen tenant: DELETE → 204; nogmaals → 404.
        assertThat(call(HttpMethod.DELETE, "/planning/shoppinglist/" + id, null, h)
                .getStatusCode().value()).isEqualTo(204);
        assertThat(call(HttpMethod.DELETE, "/planning/shoppinglist/" + id, null, h)
                .getStatusCode().value()).isEqualTo(404);
    }

    @Test
    void boodschappenValidatieGeeft400() throws Exception {
        HttpHeaders h = tenant("u-1", "h-1");

        // Aantal zonder eenheid → 400.
        ResponseEntity<String> noUnit = call(HttpMethod.POST, "/planning/shoppinglist",
                Map.of("name", "Melk", "quantity", 2.0), h);
        assertThat(noUnit.getStatusCode().value()).isEqualTo(400);
        assertThat(json.readTree(noUnit.getBody()).path("code").asString())
                .isEqualTo("VALIDATION_ERROR");

        // Aantal ≤ 0 → 400.
        ResponseEntity<String> neg = call(HttpMethod.POST, "/planning/shoppinglist",
                Map.of("name", "Melk", "quantity", -1.0, "unit", "liter"), h);
        assertThat(neg.getStatusCode().value()).isEqualTo(400);

        // Lege naam → 400.
        ResponseEntity<String> blank = call(HttpMethod.POST, "/planning/shoppinglist",
                Map.of("name", "   "), h);
        assertThat(blank.getStatusCode().value()).isEqualTo(400);

        // Niets is aangemaakt.
        assertThat(getJson(url("/planning/shoppinglist"), h).path("items").size()).isZero();
    }

    @Test
    void boodschappenAllesWissenToontLegeLijst() throws Exception {
        HttpHeaders h = tenant("u-1", "h-1");
        call(HttpMethod.POST, "/planning/shoppinglist", Map.of("name", "A"), h);
        call(HttpMethod.POST, "/planning/shoppinglist", Map.of("name", "B"), h);
        assertThat(getJson(url("/planning/shoppinglist"), h).path("items").size()).isEqualTo(2);

        assertThat(call(HttpMethod.DELETE, "/planning/shoppinglist", null, h)
                .getStatusCode().value()).isEqualTo(204);
        assertThat(getJson(url("/planning/shoppinglist"), h).path("items").size()).isZero();
        // Opnieuw leeg wissen mag (idempotent).
        assertThat(call(HttpMethod.DELETE, "/planning/shoppinglist", null, h)
                .getStatusCode().value()).isEqualTo(204);
    }

    @Test
    void sseStreamOntvangtMutatieEventsVoorDitHuishouden() throws Exception {
        HttpHeaders h = tenant("u-1", "h-1");
        String uri = url("/planning/shoppinglist/events");

        // Open een SSE-verbinding (JDK HttpClient, streaming lines).
        java.net.http.HttpClient client = java.net.http.HttpClient.newHttpClient();
        java.net.http.HttpRequest req = java.net.http.HttpRequest.newBuilder()
                .uri(java.net.URI.create(uri))
                .header("Accept", "text/event-stream")
                .header("X-User-Id", "u-1")
                .header("X-Household-Id", "h-1")
                .GET().build();
        java.net.http.HttpResponse<java.util.stream.Stream<String>> resp =
                client.send(req, java.net.http.HttpResponse.BodyHandlers.ofLines());

        java.util.Queue<String> q = new java.util.concurrent.ConcurrentLinkedQueue<>();
        java.util.concurrent.ExecutorService pool = java.util.concurrent.Executors.newSingleThreadExecutor();
        pool.submit(() -> {
            var it = resp.body().iterator();
            try {
                while (it.hasNext() && q.size() < 20) {
                    q.add(it.next());
                }
            } catch (Exception ignored) {
                // Stream gesloten door de test → normaal einde.
            }
        });
        try {
            // 1) Item toevoegen → event:item-added met de naam in de data.
            call(HttpMethod.POST, "/planning/shoppinglist",
                    Map.of("name", "SSE-Melk"), h);
            awaitLine(q, "event:item-added", 5000);
            assertThat(q).anySatisfy(line ->
                    assertThat(line).startsWith("data:{").contains("SSE-Melk"));

            // 2) Item verwijderen → event:item-removed.
            String id = getJson(url("/planning/shoppinglist"), h)
                    .path("items").get(0).path("id").asString();
            call(HttpMethod.DELETE, "/planning/shoppinglist/" + id, null, h);
            awaitLine(q, "event:item-removed", 5000);

            // 3) Alles wissen → event:list-cleared.
            call(HttpMethod.POST, "/planning/shoppinglist", Map.of("name", "X"), h);
            call(HttpMethod.DELETE, "/planning/shoppinglist", null, h);
            awaitLine(q, "event:list-cleared", 5000);
        } finally {
            pool.shutdownNow();
        }
    }

    private static void awaitLine(java.util.Queue<String> q, String expected,
                                  long timeoutMs) throws InterruptedException {
        long deadline = System.currentTimeMillis() + timeoutMs;
        while (System.currentTimeMillis() < deadline) {
            if (q.stream().anyMatch(expected::equals)) {
                return;
            }
            Thread.sleep(25);
        }
        throw new AssertionError("Timeout op SSE-event '" + expected + "' — ontvangen: " + q);
    }

    // ── Missing-items (v0.1.34) ───────────────────────────────────────

    @Test
    void missingItemsBerekentSomVerbruikMinVoorraad() throws Exception {
        HttpHeaders h = tenant("u-1", "h-1");
        // Weekplan: r-kip (2,0 kg; 1,0 kg in huis → 1,0 tekort) +
        // r-pesto (0,2 kg; Tom vermijdt pesto → avoidedBy).
        call(HttpMethod.POST, "/planning/meals",
                Map.of("date", day(0), "recipeId", "r-kip", "type", "MAIN"), h);
        call(HttpMethod.POST, "/planning/meals",
                Map.of("date", day(1), "recipeId", "r-pesto", "type", "MAIN"), h);

        JsonNode res = getJson(url("/planning/missing-items?from=" + day(0)), h);
        assertThat(res.path("unavailable").asBoolean()).isFalse();
        assertThat(res.path("mealsCount").asInt()).isEqualTo(2);

        JsonNode kip = itemByName(res.path("items"), "Kip");
        assertThat(kip.path("quantity").asDouble()).isEqualTo(1.0);
        assertThat(kip.path("unit").asString()).isEqualTo("kg");
        assertThat(kip.path("avoidedBy").size()).isZero();

        JsonNode pesto = itemByName(res.path("items"), "Pesto");
        assertThat(pesto.path("quantity").asDouble()).isEqualTo(0.2);
        List<String> avoided = new java.util.ArrayList<>();
        pesto.path("avoidedBy").forEach(n -> avoided.add(n.asString()));
        assertThat(avoided).contains("u-1");
    }

    private static JsonNode itemByName(JsonNode items, String name) {
        for (JsonNode i : items) {
            if (name.equals(i.path("name").asString())) {
                return i;
            }
        }
        throw new AssertionError("Geen item '" + name + "' in: " + items);
    }

    @Test
    void missingItemsZonderWeekplanIsLeegEnBuitenHuishoudenIs404() throws Exception {
        // Geen maaltijden in het venster → leeg, géén fout.
        JsonNode res = getJson(url("/planning/missing-items?from=2026-06-08"),
                tenant("u-1", "h-1"));
        assertThat(res.path("items").size()).isZero();
        assertThat(res.path("mealsCount").asInt()).isZero();

        // Buiten-je-tenant = 404 (anti-lek), níét 502.
        ResponseEntity<String> cross = call(HttpMethod.GET,
                "/planning/missing-items?from=" + WEEK, null, tenant("u-1", "h-x"));
        assertThat(cross.getStatusCode().value()).isEqualTo(404);
        assertThat(json.readTree(cross.getBody()).path("code").asString())
                .isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void fromMissingToegtEnSlaatAlOngevinkteItemsOver() throws Exception {
        HttpHeaders h = tenant("u-1", "h-1");
        call(HttpMethod.POST, "/planning/meals",
                Map.of("date", day(0), "recipeId", "r-kip", "type", "MAIN"), h);

        // 1) Tekort (Kip 1,0 kg) wordt toegevoegd.
        JsonNode first = json.readTree(call(HttpMethod.POST,
                "/planning/shoppinglist/from-missing",
                Map.of("from", day(0)), h).getBody());
        assertThat(first.path("added").size()).isEqualTo(1);
        assertThat(first.path("skipped").asInt()).isZero();
        String kipId = first.path("added").get(0).path("id").asString();
        assertThat(first.path("added").get(0).path("name").asString()).isEqualTo("Kip");
        assertThat(first.path("added").get(0).path("quantity").asDouble()).isEqualTo(1.0);

        // 2) Al (ongevinkt) op de lijst → overgeslagen.
        JsonNode second = json.readTree(call(HttpMethod.POST,
                "/planning/shoppinglist/from-missing",
                Map.of("from", day(0)), h).getBody());
        assertThat(second.path("added").size()).isZero();
        assertThat(second.path("skipped").asInt()).isEqualTo(1);

        // 3) Na het afvinken mag het wél opnieuw (de oude is afgehaald).
        call(HttpMethod.PATCH, "/planning/shoppinglist/" + kipId,
                Map.of("checked", true), h);
        JsonNode third = json.readTree(call(HttpMethod.POST,
                "/planning/shoppinglist/from-missing",
                Map.of("from", day(0)), h).getBody());
        assertThat(third.path("added").size()).isEqualTo(1);
        assertThat(third.path("skipped").asInt()).isZero();
    }
}
