package be.kitchensync.recipe;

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
import org.springframework.http.ResponseEntity;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.web.client.RestTemplate;
import org.testcontainers.containers.MongoDBContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;

import java.util.ArrayList;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Integratie (Testcontainers, echte MongoDB) voor de allergen-masterlist
 * uit API.md §4: seed EU-14 bij opstart, {@code GET /recipes/allergens}
 * met {@code {id, name, examples[]}}, auth vereist (401 zonder header).
 */
@Testcontainers
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class AllergensIntegrationTest {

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
    }

    @Test
    void allergensReturnsSeededEu14WithExamples() {
        ResponseEntity<String> response = rest.exchange(
                "http://localhost:" + port + "/recipes/allergens",
                HttpMethod.GET, new HttpEntity<>(authHeaders()), String.class);

        assertThat(response.getStatusCode().value()).isEqualTo(200);

        JsonNode root = json.readTree(response.getBody());
        assertThat(root.isArray()).isTrue();
        assertThat(root).hasSize(14);

        // Volgorde = seed-volgorde (EU-14), eerste is gluten.
        assertThat(root.get(0).get("id").asString()).isEqualTo("gluten");
        assertThat(root.get(13).get("id").asString()).isEqualTo("schelpdieren");

        // Iedere entry heeft id + name + niet-lege examples (tooltip).
        for (JsonNode entry : root) {
            assertThat(entry.get("id").asString()).isNotBlank();
            assertThat(entry.get("name").asString()).isNotBlank();
            assertThat(entry.get("examples").isArray()).isTrue();
            assertThat(entry.get("examples")).isNotEmpty();
        }

        // Spot-checks: voorbeelden per allergene.
        assertThat(texts(find(root, "gluten").get("examples"))).contains("Tarwe");
        assertThat(texts(find(root, "noten").get("examples"))).contains("Amandel");
        assertThat(find(root, "kreeftachtigen").get("name").asString()).isEqualTo("Kreeftachtigen");
        assertThat(texts(find(root, "sesam").get("examples"))).contains("Tahini");
    }

    @Test
    void allergensWithoutAuthHeaderReturns401() {
        ResponseEntity<String> response = rest.exchange(
                "http://localhost:" + port + "/recipes/allergens",
                HttpMethod.GET, new HttpEntity<>(new HttpHeaders()), String.class);

        assertThat(response.getStatusCode().value()).isEqualTo(401);
        assertThat(response.getBody()).contains("UNAUTHENTICATED");
    }

    private static List<String> texts(JsonNode array) {
        List<String> out = new ArrayList<>();
        array.forEach(node -> out.add(node.asString()));
        return out;
    }

    private static JsonNode find(JsonNode root, String id) {
        for (JsonNode entry : root) {
            if (entry.get("id").asString().equals(id)) {
                return entry;
            }
        }
        throw new AssertionError("allergene niet gevonden: " + id);
    }

    private HttpHeaders authHeaders() {
        HttpHeaders headers = new HttpHeaders();
        headers.set("X-User-Id", "00000000-0000-4000-8000-000000000001");
        headers.set("X-Household-Id", "00000000-0000-4000-8000-000000000002");
        headers.set("X-Household-Role", "OWNER");
        return headers;
    }
}
