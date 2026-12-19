package be.kitchensync.stock;

import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import be.kitchensync.stock.repository.DiscardLogRepository;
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

    @Autowired
    DiscardLogRepository discardLogs;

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
        discardLogs.deleteAll();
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
        createItem(headers, loc.get("id").asString(), "Melk", 1, "fles", null);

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
        createLocation(headers, "IJSKAST", "koelkast", "keuken");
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
        JsonNode item = createItem(headers, null, "Melk", 1, "fles", null);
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
                        "quantity", 1, "unit", "fles"), headers),
                String.class);
        assertThat(created.getStatusCode().value()).isEqualTo(404);

        // Alleen productId óf customName vereist.
        ResponseEntity<String> noName = rest.exchange(
                "http://localhost:" + port + "/stock/inventory",
                HttpMethod.POST,
                new HttpEntity<>(Map.of("quantity", 1, "unit", "stuks"), headers),
                String.class);
        assertThat(noName.getStatusCode().value()).isEqualTo(400);
        assertThat(json.readTree(noName.getBody()).get("code").asString()).isEqualTo("VALIDATION_ERROR");
    }

    @Test
    void consumeFullAndPartial() {
        HttpHeaders headers = tenant("u-1", "h-1");

        JsonNode full = createItem(headers, null, "Eieren", 6, "stuks", null);
        JsonNode part = createItem(headers, null, "Yoghurt", 4, "potten", null);

        // Volledig: 204, item verdwenen.
        ResponseEntity<String> c1 = rest.exchange(
                "http://localhost:" + port + "/stock/inventory/" + full.get("id").asString() + "/consume",
                HttpMethod.POST, new HttpEntity<>(headers), String.class);
        assertThat(c1.getStatusCode().value()).isEqualTo(204);

        // Deels: 200 + de overgebleven hoeveelheid (4 − 2 = 2).
        ResponseEntity<String> c2 = rest.exchange(
                "http://localhost:" + port + "/stock/inventory/" + part.get("id").asString() + "/consume",
                HttpMethod.POST,
                new HttpEntity<>(Map.of("usedQuantity", 2), headers),
                String.class);
        assertThat(c2.getStatusCode().value()).isEqualTo(200);
        assertThat(json.readTree(c2.getBody()).get("quantity").asDouble()).isEqualTo(2);

        // Overzicht: alleen Yoghurt over.
        assertThat(statusBody(headers, "/stock/inventory")).hasSize(1).first()
                .satisfies(n -> assertThat(n.get("customName").asString()).isEqualTo("Yoghurt"));
    }

    @Test
    void expiringReturnsSoonAndAlreadyExpired() {
        HttpHeaders headers = tenant("u-1", "h-1");

        createItem(headers, null, "Zuurkool", 1, "pot", LocalDate.now().minusDays(1).toString());
        createItem(headers, null, "Melk", 1, "fles", LocalDate.now().plusDays(3).toString());
        createItem(headers, null, "Rijst", 1, "kg", LocalDate.now().plusDays(400).toString());

        assertThat(statusBody(headers, "/stock/inventory/expiring?days=7")).hasSize(2);
        assertThat(statusBody(headers, "/stock/inventory")).hasSize(3);
    }

    @Test
    void searchMatchesCustomNameAndQuantity() {
        HttpHeaders headers = tenant("u-1", "h-1");

        createItem(headers, null, "Bananen", 1, "bos", null);
        createItem(headers, null, "Kiwi's", 3, "stuks", null);

        assertThat(statusBody(headers, "/stock/inventory?search=bananen"))
                .hasSize(1)
                .first()
                .satisfies(n -> assertThat(n.get("customName").asString()).isEqualTo("Bananen"));
    }

    // ── Voedselveiligheid v0.1.29 (thaw / refreeze / split / restjes) ──

    @Test
    void thawCycleAndRefreezeGuard() {
        HttpHeaders headers = tenant("u-1", "h-1");
        JsonNode vriezer = createLocation(headers, "DIEPVRIEZER", "Vriezer", "keuken");
        JsonNode koelkast = createLocation(headers, "IJSKAST", "IJskast", "keuken");
        JsonNode bonen = createItem(headers, vriezer.get("id").asString(),
                "Bonengras", 1000, "g", null);

        // Uit de vriezer → automatisch thawed = true.
        ResponseEntity<String> uit = rest.exchange(
                "http://localhost:" + port + "/stock/inventory/" + bonen.get("id").asString(),
                HttpMethod.PATCH,
                new HttpEntity<>(Map.of("locationId", koelkast.get("id").asString()), headers),
                String.class);
        assertThat(uit.getStatusCode().value()).isEqualTo(200);
        JsonNode na = json.readTree(uit.getBody());
        assertThat(na.get("thawed").asBoolean()).isTrue();

        // Terug in de vriezer zonder bevestiging → 409 REFREEZE_CONFIRMATION_REQUIRED.
        ResponseEntity<String> geweigerd = rest.exchange(
                "http://localhost:" + port + "/stock/inventory/" + bonen.get("id").asString(),
                HttpMethod.PATCH,
                new HttpEntity<>(Map.of("locationId", vriezer.get("id").asString()), headers),
                String.class);
        assertThat(geweigerd.getStatusCode().value()).isEqualTo(409);
        JsonNode err = json.readTree(geweigerd.getBody());
        assertThat(err.get("code").asString()).isEqualTo("REFREEZE_CONFIRMATION_REQUIRED");

        // Item blijft in de koelkast.
        assertThat(statusBody(headers, "/stock/inventory")).first()
                .satisfies(n -> assertThat(n.get("locationId").asString()).isEqualTo(
                        koelkast.get("id").asString()));

        // Met expliciete bevestiging → toegestaan, thawed-blanco blijft staan.
        ResponseEntity<String> bevestigd = rest.exchange(
                "http://localhost:" + port + "/stock/inventory/" + bonen.get("id").asString(),
                HttpMethod.PATCH,
                new HttpEntity<>(Map.of("locationId", vriezer.get("id").asString(),
                        "confirmRefreeze", true), headers),
                String.class);
        assertThat(bevestigd.getStatusCode().value()).isEqualTo(200);
        JsonNode terug = json.readTree(bevestigd.getBody());
        assertThat(terug.get("locationId").asString()).isEqualTo(vriezer.get("id").asString());
        assertThat(terug.get("thawed").asBoolean()).isTrue();

        // User-override: thawed = false → herinvriezen mag weer zonder bevestiging.
        ResponseEntity<String> override = rest.exchange(
                "http://localhost:" + port + "/stock/inventory/" + bonen.get("id").asString(),
                HttpMethod.PATCH,
                new HttpEntity<>(Map.of("thawed", false), headers),
                String.class);
        assertThat(override.getStatusCode().value()).isEqualTo(200);
        assertThat(json.readTree(override.getBody()).get("thawed").asBoolean()).isFalse();
    }

    @Test
    void splitOutOfFreezerThawsOnlyThePiece() {
        HttpHeaders headers = tenant("u-1", "h-1");
        JsonNode vriezer = createLocation(headers, "DIEPVRIEZER", "Vriezer", "keuken");
        JsonNode koelkast = createLocation(headers, "IJSKAST", "IJskast", "keuken");
        JsonNode bonen = createItem(headers, vriezer.get("id").asString(),
                "Bonengras", 1000, "g", null);

        ResponseEntity<String> split = rest.exchange(
                "http://localhost:" + port + "/stock/inventory/" + bonen.get("id").asString() + "/split",
                HttpMethod.POST,
                new HttpEntity<>(Map.of("splitQuantity", 250,
                        "splitUnit", "g",
                        "locationId", koelkast.get("id").asString()), headers),
                String.class);
        assertThat(split.getStatusCode().value()).isEqualTo(200);
        JsonNode stuk = json.readTree(split.getBody());

        // Nieuw item (andere id), in de koelkast, ontdooide.
        assertThat(stuk.get("id").asString()).isNotEqualTo(bonen.get("id").asString());
        assertThat(stuk.get("locationId").asString()).isEqualTo(koelkast.get("id").asString());
        assertThat(stuk.get("quantity").asDouble()).isEqualTo(250);
        assertThat(stuk.get("thawed").asBoolean()).isTrue();
        assertThat(stuk.get("customName").asString()).isEqualTo("Bonengras");

        // Origineel: 750 g (1000 − 250), nog in de vriezer, nog niet ontdooide.
        assertThat(statusBody(headers, "/stock/inventory")).hasSize(2);
        JsonNode origineel = statusBody(headers,
                "/stock/inventory?locationId=" + vriezer.get("id").asString()).get(0);
        assertThat(origineel.get("quantity").asDouble()).isEqualTo(750);
        assertThat(origineel.get("thawed").asBoolean()).isFalse();

        // Splitsen = aangebroken (v0.1.30): beide stukken per definitie
        // geopend, op dezelfde dag.
        assertThat(stuk.get("openedAt").asString()).isEqualTo(LocalDate.now().toString());
        assertThat(origineel.get("openedAt").asString()).isEqualTo(LocalDate.now().toString());
    }

    @Test
    void patchPartialMoveMarksUnopenedItemOpened() {
        HttpHeaders headers = tenant("u-1", "h-1");
        JsonNode koelkast = createLocation(headers, "IJSKAST", "IJskast", "keuken");
        JsonNode kast = createLocation(headers, "KAST", "Kast", "keuken");
        JsonNode bloem = createItem(headers, koelkast.get("id").asString(),
                "Bloem", 1000, "g", null);

        // Deels verplaatsen (locatie-wissel + nieuwe hoeveelheid) =
        // per definitie aangebroken (v0.1.30).
        ResponseEntity<String> patched = rest.exchange(
                "http://localhost:" + port + "/stock/inventory/" + bloem.get("id").asString(),
                HttpMethod.PATCH,
                new HttpEntity<>(Map.of("locationId", kast.get("id").asString(),
                        "quantity", 750), headers),
                String.class);
        assertThat(patched.getStatusCode().value()).isEqualTo(200);
        JsonNode result = json.readTree(patched.getBody());
        assertThat(result.get("locationId").asString()).isEqualTo(kast.get("id").asString());
        assertThat(result.get("quantity").asDouble()).isEqualTo(750);
        assertThat(result.get("openedAt").asString()).isEqualTo(LocalDate.now().toString());

        // Volledige verplaatsing (zonder hoeveelheid) raakt de status níét aan.
        ResponseEntity<String> geheel = rest.exchange(
                "http://localhost:" + port + "/stock/inventory/" + bloem.get("id").asString(),
                HttpMethod.PATCH,
                new HttpEntity<>(Map.of("locationId", koelkast.get("id").asString()), headers),
                String.class);
        assertThat(geheel.getStatusCode().value()).isEqualTo(200);
        // De (vandaag ingestelde) openingsdatum blijft gewoon staan.
        assertThat(json.readTree(geheel.getBody()).get("openedAt").asString())
                .isEqualTo(LocalDate.now().toString());
    }

    @Test
    void splitPieceIntoFreezerRespectsGuard() {
        HttpHeaders headers = tenant("u-1", "h-1");
        JsonNode koelkast = createLocation(headers, "IJSKAST", "IJskast", "keuken");
        JsonNode vriezer = createLocation(headers, "DIEPVRIEZER", "Vriezer", "keuken");
        // Ontdooide item in de koelkast (thawed = true via create).
        var body = new java.util.LinkedHashMap<String, Object>();
        body.put("locationId", koelkast.get("id").asString());
        body.put("customName", "Kip");
        body.put("quantity", 4);
        body.put("unit", "stuks");
        body.put("thawed", true);
        ResponseEntity<String> created = rest.exchange(
                "http://localhost:" + port + "/stock/inventory",
                HttpMethod.POST, new HttpEntity<>(body, headers), String.class);
        assertThat(created.getStatusCode().value()).isEqualTo(200);
        JsonNode kip = json.readTree(created.getBody());

        // Split naar de vriezer zonder bevestiging → 409.
        ResponseEntity<String> geweigerd = rest.exchange(
                "http://localhost:" + port + "/stock/inventory/" + kip.get("id").asString() + "/split",
                HttpMethod.POST,
                new HttpEntity<>(Map.of("splitQuantity", 1,
                        "splitUnit", "stuks",
                        "locationId", vriezer.get("id").asString()), headers),
                String.class);
        assertThat(geweigerd.getStatusCode().value()).isEqualTo(409);
        assertThat(json.readTree(geweigerd.getBody()).get("code").asString())
                .isEqualTo("REFREEZE_CONFIRMATION_REQUIRED");

        // Origineel ongewijzigd (transactie teruggezet).
        assertThat(statusBody(headers, "/stock/inventory")).hasSize(1);
    }

    @Test
    void leftoversGetDefaultExpiryPerLocationType() {
        HttpHeaders headers = tenant("u-1", "h-1");
        JsonNode koelkast = createLocation(headers, "IJSKAST", "IJskast", "keuken");
        JsonNode vriezer = createLocation(headers, "DIEPVRIEZER", "Vriezer", "keuken");
        JsonNode kast = createLocation(headers, "KAST", "Kast", "keuken");

        // Zonder locatie (Inname) → koelkast-default (+3d).
        JsonNode restje = leftover(headers, null, "Gekookte kip");
        assertThat(restje.get("expiresAt").asString())
                .isEqualTo(LocalDate.now().plusDays(3).toString());

        // In de vriezer → +90d.
        JsonNode restjeVriezer = leftover(headers, vriezer.get("id").asString(), "Gekookte kip");
        assertThat(restjeVriezer.get("expiresAt").asString())
                .isEqualTo(LocalDate.now().plusDays(90).toString());

        // In de kast → +2d (minder dan de koelkast).
        JsonNode restjeKast = leftover(headers, kast.get("id").asString(), "Gekookte kip");
        assertThat(restjeKast.get("expiresAt").asString())
                .isEqualTo(LocalDate.now().plusDays(2).toString());

        // Expliciete datum wint altijd.
        String expliciet = LocalDate.now().plusDays(1).toString();
        ResponseEntity<String> metDatum = rest.exchange(
                "http://localhost:" + port + "/stock/inventory",
                HttpMethod.POST,
                new HttpEntity<>(new java.util.LinkedHashMap<>(Map.of(
                        "locationId", koelkast.get("id").asString(),
                        "customName", "Gekookte kip",
                        "quantity", 2,
                        "unit", "porties",
                        "expiresAt", expliciet,
                        "source", Map.of("type", "PREPARED_MEAL"))), headers),
                String.class);
        assertThat(json.readTree(metDatum.getBody()).get("expiresAt").asString()).isEqualTo(expliciet);
    }

    private JsonNode leftover(HttpHeaders headers, String locationId, String name) {
        var body = new java.util.LinkedHashMap<String, Object>();
        if (locationId != null) {
            body.put("locationId", locationId);
        }
        body.put("customName", name);
        body.put("quantity", 2);
        body.put("unit", "porties");
        body.put("source", Map.of("type", "PREPARED_MEAL"));
        ResponseEntity<String> created = rest.exchange(
                "http://localhost:" + port + "/stock/inventory",
                HttpMethod.POST, new HttpEntity<>(body, headers), String.class);
        assertThat(created.getStatusCode().value()).isEqualTo(200);
        return json.readTree(created.getBody());
    }

    // ── Interne cascade ─────────────────────────────────────────────

    @Test
    void internalCascadeDeletesAllHouseholdData() {
        HttpHeaders headers = tenant("u-1", "h-1");
        createLocation(headers, "IJSKAST", "IJskast", "keuken");
        createItem(headers, null, "Melk", 1, "fles", null);

        // Auth-service stuurt X-User-Id mee (HouseholdCascadeClient).
        HttpHeaders internal = new HttpHeaders();
        internal.set("X-User-Id", "u-1");
        ResponseEntity<String> deleted = rest.exchange(
                "http://localhost:" + port + "/internal/households/h-1",
                HttpMethod.DELETE, new HttpEntity<>(internal), String.class);
        assertThat(deleted.getStatusCode().value()).isEqualTo(204);

        assertThat(statusBody(headers, "/stock/locations")).isEmpty();
        assertThat(statusBody(headers, "/stock/inventory")).isEmpty();
        assertThat(discardLogs.count()).isZero();
    }

    // ── Discard-log & stats (v0.1.35) ───────────────────────────────

    @Test
    void deleteExpiredItemIsCountedAsExpired() {
        HttpHeaders headers = tenant("u-1", "h-1");
        JsonNode item = createItem(headers, null, "Oude melk", 1, "fles",
                LocalDate.now().minusDays(1).toString());

        ResponseEntity<String> deleted = rest.exchange(
                "http://localhost:" + port + "/stock/inventory/" + item.get("id").asString(),
                HttpMethod.DELETE, new HttpEntity<>(headers), String.class);
        assertThat(deleted.getStatusCode().value()).isEqualTo(204);

        JsonNode stats = discardStats(headers);
        assertThat(stats.get("week").get("expired").asLong()).isEqualTo(1);
        assertThat(stats.get("month").get("expired").asLong()).isEqualTo(1);
        assertThat(stats.get("year").get("expired").asLong()).isEqualTo(1);
        // Niet weggegooid (nog in verval → "verlopen").
        assertThat(stats.get("week").get("discarded").asLong()).isZero();
    }

    @Test
    void deleteUnexpiredItemIsCountedAsDiscarded() {
        HttpHeaders headers = tenant("u-1", "h-1");
        JsonNode item = createItem(headers, null, "Melk", 1, "fles", null);

        rest.exchange(
                "http://localhost:" + port + "/stock/inventory/" + item.get("id").asString(),
                HttpMethod.DELETE, new HttpEntity<>(headers), String.class);

        JsonNode stats = discardStats(headers);
        assertThat(stats.get("week").get("discarded").asLong()).isEqualTo(1);
        assertThat(stats.get("year").get("discarded").asLong()).isEqualTo(1);
        assertThat(stats.get("week").get("expired").asLong()).isZero();
    }

    @Test
    void consumeIsNeverCountedAsDiscard() {
        HttpHeaders headers = tenant("u-1", "h-1");
        JsonNode item = createItem(headers, null, "Boter", 1, "pak",
                LocalDate.now().minusDays(2).toString());

        // Volledig verbruiken (body leeg = 204).
        ResponseEntity<String> consumed = rest.exchange(
                "http://localhost:" + port + "/stock/inventory/" + item.get("id").asString() + "/consume",
                HttpMethod.POST, new HttpEntity<>(headers), String.class);
        assertThat(consumed.getStatusCode().value()).isEqualTo(204);

        JsonNode stats = discardStats(headers);
        assertThat(stats.get("week").get("expired").asLong()).isZero();
        assertThat(stats.get("week").get("discarded").asLong()).isZero();
        assertThat(stats.get("year").get("expired").asLong()).isZero();
    }

    @Test
    void discardStatsAreIsolatedPerHousehold() {
        HttpHeaders h1 = tenant("u-1", "h-1");
        HttpHeaders h2 = tenant("u-2", "h-2");

        JsonNode item = createItem(h1, null, "Melk", 1, "fles",
                LocalDate.now().minusDays(1).toString());
        rest.exchange(
                "http://localhost:" + port + "/stock/inventory/" + item.get("id").asString(),
                HttpMethod.DELETE, new HttpEntity<>(h1), String.class);

        // h-1 ziet 1 verlopen; h-2 ziet niets.
        assertThat(discardStats(h1).get("week").get("expired").asLong()).isEqualTo(1);
        JsonNode other = discardStats(h2);
        assertThat(other.get("week").get("expired").asLong()).isZero();
        assertThat(other.get("week").get("discarded").asLong()).isZero();
    }

    private JsonNode discardStats(HttpHeaders headers) {
        ResponseEntity<String> response = rest.exchange(
                "http://localhost:" + port + "/stock/inventory/discard-stats",
                HttpMethod.GET, new HttpEntity<>(headers), String.class);
        assertThat(response.getStatusCode().value()).isEqualTo(200);
        return json.readTree(response.getBody());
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
                                String name, double quantity, String unit, String expiresAt) {
        var body = new java.util.LinkedHashMap<String, Object>();
        if (locationId != null) {
            body.put("locationId", locationId);
        }
        body.put("customName", name);
        body.put("quantity", quantity);
        body.put("unit", unit);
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
