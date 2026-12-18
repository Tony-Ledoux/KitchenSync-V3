package be.kitchensync.planning;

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

import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Downstream-falen (API.md §5 v0.1.33): de auth-service onbereikbaar →
 * {@code 502 CONTEXT_UNAVAILABLE} (géén 500, géén crash). Eigen context
 * met een dode auth-URL (port 1 = direct connection-refused); de
 * recipe-service blijft de fake.
 */
@Testcontainers
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class PlanningDownstream502Test {

    @Container
    static final PostgreSQLContainer<?> POSTGRES =
            new PostgreSQLContainer<>("postgres:16").withDatabaseName("planning502db");

    @DynamicPropertySource
    static void overrideProps(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", POSTGRES::getJdbcUrl);
        registry.add("spring.datasource.username", POSTGRES::getUsername);
        registry.add("spring.datasource.password", POSTGRES::getPassword);
        registry.add("planning.auth.base-url", () -> "http://127.0.0.1:1");
        registry.add("planning.recipe.base-url",
                () -> "http://127.0.0.1:" + FakeAuthAndRecipeServers.RECIPE_PORT);
    }

    @LocalServerPort
    int port;

    @Autowired
    ObjectMapper json;

    // RestTemplate zonder fout-throwen: we claimen zelf de statuscodes.
    private final RestTemplate rest = new RestTemplate(
            new org.springframework.http.client.HttpComponentsClientHttpRequestFactory());

    @BeforeEach
    void setUp() {
        rest.setErrorHandler(response -> false);
    }

    private HttpHeaders tenant(String userId, String householdId) {
        HttpHeaders h = new HttpHeaders();
        h.setContentType(org.springframework.http.MediaType.APPLICATION_JSON);
        h.set("X-User-Id", userId);
        h.set("X-Household-Id", householdId);
        return h;
    }

    @Test
    void onbereikbareAuthServiceGeeft502ContextUnavailable() {
        String base = "http://localhost:" + port;

        // Weekmenu, week, suggestions en presence — allemaal 502.
        ResponseEntity<String> menu = rest.exchange(
                base + "/planning/week-menu", HttpMethod.POST,
                new HttpEntity<>(Map.of("from", "2026-06-08"), tenant("u-1", "h-1")),
                String.class);
        assertThat(menu.getStatusCode().value()).isEqualTo(502);
        assertThat(json.readTree(menu.getBody()).path("code").asString())
                .isEqualTo("CONTEXT_UNAVAILABLE");

        ResponseEntity<String> week = rest.exchange(
                base + "/planning/week?from=2026-06-08", HttpMethod.GET,
                new HttpEntity<>(tenant("u-1", "h-1")), String.class);
        assertThat(week.getStatusCode().value()).isEqualTo(502);
        assertThat(json.readTree(week.getBody()).path("code").asString())
                .isEqualTo("CONTEXT_UNAVAILABLE");

        ResponseEntity<String> suggestions = rest.exchange(
                base + "/planning/suggestions?date=2026-06-08&type=MAIN", HttpMethod.GET,
                new HttpEntity<>(tenant("u-1", "h-1")), String.class);
        assertThat(suggestions.getStatusCode().value()).isEqualTo(502);
        assertThat(json.readTree(suggestions.getBody()).path("code").asString())
                .isEqualTo("CONTEXT_UNAVAILABLE");

        ResponseEntity<String> presence = rest.exchange(
                base + "/planning/presence/2026-06-08", HttpMethod.PATCH,
                new HttpEntity<>(Map.of("absentProfileIds", java.util.List.of()),
                        tenant("u-1", "h-1")),
                String.class);
        assertThat(presence.getStatusCode().value()).isEqualTo(502);
        assertThat(json.readTree(presence.getBody()).path("code").asString())
                .isEqualTo("CONTEXT_UNAVAILABLE");
    }
}
