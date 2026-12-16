package be.kitchensync.stock;

import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import be.kitchensync.stock.repository.InventoryRepository;
import be.kitchensync.stock.repository.LocationRepository;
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

import java.time.LocalDate;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Integratie (Testcontainers, echte Postgres) voor API.md §6:
 * opslaglocaties (CRUD + tenancy + 409), voorraad (staging-flow, consume,
 * expiring) en de interne cascade-delete.
 */
@Testcontainers
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class StockIntegrationTest {

    @Container
    static final PostgreSQLContainer<?> POSTGRES =
            new PostgreSQLContainer<>("postgres:16").withDatabaseName("stockdb");

    @DynamicPropertySource
    static void overrideProps(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", POSTGRES::getJdbcUrl);
        registry.add("spring.datasource.username", POSTGRES::getUsername);
        registry.add("spring.datasource.password", POSTGRES::getPassword);
    }

    @LocalServerPort
    int port;

    @Autowired
    ObjectMapper json;

    @Autowired
    LocationRepository locations;

    @Autowired
    InventoryRepository inventory;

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
        // De tests delen één context/DB (Testcontainers) — per test schoon beginnen.
        inventory.deleteAll();
        locations.deleteAll();
    }

    // ── Opslaglocaties ──────────────────────────────────────────────

    @Test
    void locationCrudWorks() {
        HttpHeaders headers = tenant("u-1", "h-1");

        // POST — aanmaken.
        ResponseEntity<String> created = rest.exchange(
                "http://localhost:" + port + "/stock/locations",
                HttpMethod.POST,
                new HttpEntity<>(Map.of("type", "IJSKAST", "name", "IJskast",
                        "physicalLocation", "keuken"), headers),
                String.class);
        assertThat(created.getStatusCode().value()).isEqualTo(200);
        JsonNode loc = json.readTree(created.getBody());
        String id = loc.get("id").asString();
        assertThat(id).isNotBlank();
        assertThat(loc.get("householdId").asString()).isEqualTo("h-1");
        assertThat(loc.get("type").asString()).isEqualTo("IJSKAST");
        assertThat(loc.get("name").asString()).isEqualTo("IJskast");
        assertThat(loc.get("physicalLocation").asString()).isEqualTo("keuken");

        // GET — in de lijst.
        ResponseEntity<String> list = rest.exchange(
                "http://localhost:" + port + "/stock/locations",
                HttpMethod.GET, new HttpEntity<>(headers), String.class);
        assertThat(list.getStatusCode().value()).isEqualTo(200);
        assertThat(json.readTree(list.getBody())).hasSize(1);

        // PATCH — alleen type wijzigen.
        ResponseEntity<String> patched = rest.exchange(
                "http://localhost:" + port + "/stock/locations/" + id,
                HttpMethod.PATCH,
                new HttpEntity<>(Map.of("type", "DIEPVRIEZER"), headers),
                String.class);
        assertThat(patched.getStatusCode().value()).isEqualTo(200);
        JsonNode p = json.readTree(patched.getBody());
        assertThat(p.get("type").asString()).isEqualTo("DIEPVRIEZER");
        assertThat(p.get("name").asString()).isEqualTo("IJskast");

        // DELETE — leeg → 204.
        ResponseEntity<String> deleted = rest.exchange(
                "http://localhost:" + port + "/stock/locations/" + id,
                HttpMethod.DELETE, new HttpEntity<>(headers), String.class);
        assertThat(deleted.getStatusCode().value()).isEqualTo(204);

        ResponseEntity<String> after = rest.exchange(
                "http://localhost:" + port + "/stock/locations",
                HttpMethod.GET, new HttpEntity<>(headers), String.class);
        assertThat(json.readTree(after.getBody())).isEmpty();
    }

    @Test
    void deleteUsedLocationReturns409() {
        HttpHeaders headers = tenant("u-1", "h-1");

        JsonNode loc = createLocation(headers, "KAST", "Kast", "keuken");
        createItem(headers, loc.get("id").asString(), "Melk", "1 fles", null);

        ResponseEntity<String> deleted = rest.exchange(
                "http://localhost:" + port + "/stock/locations/" + loc.get("id").asString(),
                HttpMethod.DELETE, new HttpEntity<>(headers), String.class);

        assertThat(deleted.getStatusCode().value()).isEqualTo(409);
        JsonNode err = json.readTree(deleted.getBody());
        assertThat(err.get("code").asString()).isEqualTo("CONFLICT");
        assertThat(err.get("message").asString()).contains("voorraad");

        // De locatie is er nog.
        ResponseEntity<String> list = rest.exchange(
                "http://localhost:" + port + "/stock/locations",
                HttpMethod.GET, new HttpEntity<>(headers), String.class);
        assertThat(json.readTree(list.getBody())).hasSize(1);
    }

    @Test
    void createLocationRequiresNameTypeAndRoom() {
        HttpHeaders headers = tenant("u-1", "h-1");

        ResponseEntity<String> noName = rest.exchange(
                "http://localhost:" + port + "/stock/locations",
                HttpMethod.POST,
                new HttpEntity<>(Map.of("type", "KAST", "physicalLocation", "keuken"), headers),
                String.class);
        assertThat(noName.getStatusCode().value()).isEqualTo(400);
        JsonNode err = json.readTree(noName.getBody());
        assertThat(err.get("code").asString()).isEqualTo("VALIDATION_ERROR");
        assertThat(err.get("details").get("name")).isNotNull();

        ResponseEntity<String> noType = rest.exchange(
                "http://localhost:" + port + "/stock/locations",
                HttpMethod.POST,
                new HttpEntity<>(Map.of("name", "Kast", "physicalLocation", "keuken"), headers),
                String.class);
        assertThat(noType.getStatusCode().value()).isEqualTo(400);

        // Fysieke locatie (ruimte) is verplicht — samen met de naam de unieke
        // identiteit (v0.1.19).
        ResponseEntity<String> noRoom = rest.exchange(
                "http://localhost:" + port + "/stock/locations",
                HttpMethod.POST,
                new HttpEntity<>(Map.of("type", "KAST", "name", "Kast"), headers),
                String.class);
        assertThat(noRoom.getStatusCode().value()).isEqualTo(400);
        assertThat(json.readTree(noRoom.getBody()).get("details").get("physicalLocation")).isNotNull();
    }

    @Test
    void createDuplicateNameAndRoomReturns409() {
        HttpHeaders headers = tenant("u-1", "h-1");

        // Eerste "koelkast" in de keuken → ok.
        createLocation(headers, "IJSKAST", "koelkast", "keuken");

        // Twee "koelkast" in dezelfde ruimte → 409 CONFLICT.
        ResponseEntity<String> dup = rest.exchange(
                "http://localhost:" + port + "/stock/locations",
                HttpMethod.POST,
                new HttpEntity<>(Map.of("type", "IJSKAST", "name", "koelkast",
                        "physicalLocation", "keuken"), headers),
                String.class);
        assertThat(dup.getStatusCode().value()).isEqualTo(409);
        JsonNode err = json.readTree(dup.getBody());
        assertThat(err.get("code").asString()).isEqualTo("CONFLICT");
        assertThat(err.get("message").asString()).contains("koelkast");
        assertThat(err.get("message").asString()).contains("keuken");

        // Nog steeds maar één locatie.
        assertThat(statusBody(headers, "/stock/locations")).hasSize(1);
    }

    @Test
    void createSameNameInDifferentRoomsIsAllowed() {
        HttpHeaders headers = tenant("u-1", "h-1");

        // Zelfde naam in verschillende ruimtes mag (v0.1.19).
        createLocation(headers, "IJSKAST", "koelkast", "keuken");
        createLocation(headers, "IJSKAST", "koelkast", "gang");

        assertThat(statusBody(headers, "/stock/locations")).hasSize(2);
    }

    @Test
    void patchToDuplicateNameAndRoomReturns409() {
        HttpHeaders headers = tenant("u-1", "h-1");

        // Twee toestellen in de keuken met verschillende namen.
        JsonNode a = createLocation(headers, "IJSKAST", "koelkast", "keuken");
        JsonNode b = createLocation(headers, "DIEPVRIEZER", "vriezer", "keuken");

        // "vriezer" omnaaien naar "koelkast" (zelfde ruimte) → 409.
        ResponseEntity<String> dup = rest.exchange(
                "http://localhost:" + port + "/stock/locations/" + b.get("id").asString(),
                HttpMethod.PATCH,
                new HttpEntity<>(Map.of("name", "koelkast"), headers),
                String.class);
        assertThat(dup.getStatusCode().value()).isEqualTo(409);
        assertThat(json.readTree(dup.getBody()).get("code").asString()).isEqualTo("CONFLICT");

        // Zelfde naam in een ANDERE ruimte wél ok.
        ResponseEntity<String> ok = rest.exchange(
                "http://localhost:" + port + "/stock/locations/" + b.get("id").asString(),
                HttpMethod.PATCH,
                new HttpEntity<>(Map.of("physicalLocation", "gang"), headers),
                String.class);
        assertThat(ok.getStatusCode().value()).isEqualTo(200);
        assertThat(json.readTree(ok.getBody()).get("physicalLocation").asString()).isEqualTo("gang");
        assertThat(json.readTree(ok.getBody()).get("name").asString()).isEqualTo("vriezer");
    }

    // ── Tenancy & auth ──────────────────────────────────────────────

    @Test
    void missingTenantHeadersReturn401() {
        ResponseEntity<String> response = rest.exchange(
                "http://localhost:" + port + "/stock/locations",
                HttpMethod.GET, new HttpEntity<>(new HttpHeaders()), String.class);
        assertThat(response.getStatusCode().value()).isEqualTo(401);
        assertThat(response.getBody()).contains("UNAUTHENTICATED");
    }

    @Test
    void otherTenantsDataIsInvisible() {
        HttpHeaders a = tenant("u-1", "h-a");
        HttpHeaders b = tenant("u-1", "h-b");

        JsonNode loc = createLocation(a, "IJSKAST", "Onze ijskast", "keuken");

        // Tenant B: niet in de lijst …
        ResponseEntity<String> listB = rest.exchange(
                "http://localhost:" + port + "/stock/locations",
                HttpMethod.GET, new HttpEntity<>(b), String.class);
        assertThat(json.readTree(listB.getBody())).isEmpty();

        // … en per id 404 (anti-lek), óók bij patch/delete.
        String id = loc.get("id").asString();
        assertThat(status(HttpMethod.PATCH, "/stock/locations/" + id, Map.of("name", "x"), b)).isEqualTo(404);
        assertThat(status(HttpMethod.DELETE, "/stock/locations/" + id, null, b)).isEqualTo(404);

        // Tenant A: nog wel.
        ResponseEntity<String> listA = rest.exchange(
                "http://localhost:" + port + "/stock/locations",
                HttpMethod.GET, new HttpEntity<>(a), String.class);
        assertThat(json.readTree(listA.getBody())).hasSize(1);
    }

    // ── Voorraad + staging-flow ─────────────────────────────────────

    @Test
    void stagingFlowCreateSortAndBack() {
        HttpHeaders headers = tenant("u-1", "h-1");
        JsonNode loc = createLocation(headers, "IJSKAST", "IJskast", "keuken");

        // 1. Quick-add zonder locatie → Inname (staging).
        JsonNode item = createItem(headers, null, "Melk", "1 fles", null);
        String id = item.get("id").asString();
        assertThat(item.get("locationId").isNull()).isTrue();

        // ?staged=true → erin.
        assertThat(statusBody(headers, "/stock/inventory?staged=true"))
                .extracting(n -> n.get("customName").asString())
                .containsExactly("Melk");

        // 2. Sorteren: PATCH met locationId.
        ResponseEntity<String> moved = rest.exchange(
                "http://localhost:" + port + "/stock/inventory/" + id,
                HttpMethod.PATCH,
                new HttpEntity<>(Map.of("locationId", loc.get("id").asString()), headers),
                String.class);
        assertThat(moved.getStatusCode().value()).isEqualTo(200);
        assertThat(json.readTree(moved.getBody()).get("locationId").asString())
                .isEqualTo(loc.get("id").asString());

        // ?staged=true → er niet meer; ?locationId=… → er wél.
        assertThat(statusBody(headers, "/stock/inventory?staged=true")).isEmpty();
        assertThat(statusBody(headers,
                "/stock/inventory?locationId=" + loc.get("id").asString())).hasSize(1);

        // 3. Terugbrengen: PATCH staged:true.
        ResponseEntity<String> back = rest.exchange(
                "http://localhost:" + port + "/stock/inventory/" + id,
                HttpMethod.PATCH,
                new HttpEntity<>(Map.of("staged", true), headers),
                String.class);
        assertThat(back.getStatusCode().value()).isEqualTo(200);
        assertThat(json.readTree(back.getBody()).get("locationId").isNull()).isTrue();
    }

    @Test
    void itemToUnknownLocationReturns404() {
        HttpHeaders headers = tenant("u-1", "h-1");

        ResponseEntity<String> created = rest.exchange(
                "http://localhost:" + port + "/stock/inventory",
                HttpMethod.POST,
                new HttpEntity<>(Map.of(
                        "locationId", "geen-zo-locatie",
                        "customName", "Melk",
                        "quantityText", "1 fles"), headers),
                String.class);
        assertThat(created.getStatusCode().value()).isEqualTo(404);

        // Alleen productId óf customName vereist.
        ResponseEntity<String> noName = rest.exchange(
                "http://localhost:" + port + "/stock/inventory",
                HttpMethod.POST,
                new HttpEntity<>(Map.of("quantityText", "1"), headers),
                String.class);
        assertThat(noName.getStatusCode().value()).isEqualTo(400);
        assertThat(json.readTree(noName.getBody()).get("code").asString()).isEqualTo("VALIDATION_ERROR");
    }

    @Test
    void consumeFullAndPartial() {
        HttpHeaders headers = tenant("u-1", "h-1");

        JsonNode full = createItem(headers, null, "Eieren", "6 stuks", null);
        JsonNode part = createItem(headers, null, "Yoghurt", "4 potten", null);

        // Volledig: 204, item verdwenen.
        ResponseEntity<String> c1 = rest.exchange(
                "http://localhost:" + port + "/stock/inventory/" + full.get("id").asString() + "/consume",
                HttpMethod.POST, new HttpEntity<>(headers), String.class);
        assertThat(c1.getStatusCode().value()).isEqualTo(204);

        // Deels: 200 + de overgebleven hoeveelheid.
        ResponseEntity<String> c2 = rest.exchange(
                "http://localhost:" + port + "/stock/inventory/" + part.get("id").asString() + "/consume",
                HttpMethod.POST,
                new HttpEntity<>(Map.of("quantityText", "2 potten"), headers),
                String.class);
        assertThat(c2.getStatusCode().value()).isEqualTo(200);
        assertThat(json.readTree(c2.getBody()).get("quantityText").asString()).isEqualTo("2 potten");

        // Overzicht: alleen Yoghurt over.
        assertThat(statusBody(headers, "/stock/inventory")).hasSize(1).first()
                .satisfies(n -> assertThat(n.get("customName").asString()).isEqualTo("Yoghurt"));
    }

    @Test
    void expiringReturnsSoonAndAlreadyExpired() {
        HttpHeaders headers = tenant("u-1", "h-1");

        createItem(headers, null, "Zuurkool", "1 pot", LocalDate.now().minusDays(1).toString());
        createItem(headers, null, "Melk", "1 fles", LocalDate.now().plusDays(3).toString());
        createItem(headers, null, "Rijst", "1 kg", LocalDate.now().plusDays(400).toString());

        assertThat(statusBody(headers, "/stock/inventory/expiring?days=7")).hasSize(2);
        assertThat(statusBody(headers, "/stock/inventory")).hasSize(3);
    }

    @Test
    void searchMatchesCustomNameAndQuantity() {
        HttpHeaders headers = tenant("u-1", "h-1");

        createItem(headers, null, "Bananen", "1 bos", null);
        createItem(headers, null, "Kiwi's", "3 stuks", null);

        assertThat(statusBody(headers, "/stock/inventory?search=bananen"))
                .hasSize(1)
                .first()
                .satisfies(n -> assertThat(n.get("customName").asString()).isEqualTo("Bananen"));
    }

    // ── Interne cascade ─────────────────────────────────────────────

    @Test
    void internalCascadeDeletesAllHouseholdData() {
        HttpHeaders headers = tenant("u-1", "h-1");
        createLocation(headers, "IJSKAST", "IJskast", "keuken");
        createItem(headers, null, "Melk", "1 fles", null);

        // Auth-service stuurt X-User-Id mee (HouseholdCascadeClient).
        HttpHeaders internal = new HttpHeaders();
        internal.set("X-User-Id", "u-1");
        ResponseEntity<String> deleted = rest.exchange(
                "http://localhost:" + port + "/internal/households/h-1",
                HttpMethod.DELETE, new HttpEntity<>(internal), String.class);
        assertThat(deleted.getStatusCode().value()).isEqualTo(204);

        assertThat(statusBody(headers, "/stock/locations")).isEmpty();
        assertThat(statusBody(headers, "/stock/inventory")).isEmpty();
    }

    // ── Helpers ─────────────────────────────────────────────────────

    private HttpHeaders tenant(String userId, String householdId) {
        HttpHeaders headers = new HttpHeaders();
        headers.set("X-User-Id", userId);
        headers.set("X-Household-Id", householdId);
        headers.set("X-Household-Role", "OWNER");
        return headers;
    }

    private JsonNode createLocation(HttpHeaders headers, String type, String name, String room) {
        ResponseEntity<String> created = rest.exchange(
                "http://localhost:" + port + "/stock/locations",
                HttpMethod.POST,
                new HttpEntity<>(Map.of("type", type, "name", name, "physicalLocation", room), headers),
                String.class);
        assertThat(created.getStatusCode().value()).isEqualTo(200);
        return json.readTree(created.getBody());
    }

    private JsonNode createItem(HttpHeaders headers, String locationId,
                                String name, String quantity, String expiresAt) {
        var body = new java.util.LinkedHashMap<String, Object>();
        if (locationId != null) {
            body.put("locationId", locationId);
        }
        body.put("customName", name);
        body.put("quantityText", quantity);
        if (expiresAt != null) {
            body.put("expiresAt", expiresAt);
        }
        ResponseEntity<String> created = rest.exchange(
                "http://localhost:" + port + "/stock/inventory",
                HttpMethod.POST, new HttpEntity<>(body, headers), String.class);
        assertThat(created.getStatusCode().value()).isEqualTo(200);
        return json.readTree(created.getBody());
    }

    private int status(HttpMethod method, String path, Map<String, Object> body, HttpHeaders headers) {
        ResponseEntity<String> response = rest.exchange(
                "http://localhost:" + port + path,
                method, new HttpEntity<>(body, headers), String.class);
        return response.getStatusCode().value();
    }

    private java.util.List<JsonNode> statusBody(HttpHeaders headers, String path) {
        ResponseEntity<String> response = rest.exchange(
                "http://localhost:" + port + path,
                HttpMethod.GET, new HttpEntity<>(headers), String.class);
        assertThat(response.getStatusCode().value()).isEqualTo(200);
        java.util.List<JsonNode> out = new java.util.ArrayList<>();
        json.readTree(response.getBody()).forEach(out::add);
        return out;
    }
}
