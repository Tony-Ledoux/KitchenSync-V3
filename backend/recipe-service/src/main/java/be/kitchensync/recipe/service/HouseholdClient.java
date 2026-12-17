package be.kitchensync.recipe.service;

import be.kitchensync.recipe.web.ApiException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientException;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

import java.time.Duration;
import java.util.HashSet;
import java.util.Set;

/**
 * Inter-service-client naar de auth-service (zelfde conventie als
 * ai-service's {@code ContextClient}): de kindprofielen van een huishouden
 * ophalen om te valideren dat een rating "namens kind" op een kind van
 * <b>dit</b> huishouden slaat (v0.1.31).
 *
 * <p>De gateway zit hier níét tussen, dus de tenant-headers
 * ({@code X-User-Id}/{@code X-Household-Id}) worden expliciet meegestuurd —
 * exact zoals de gateway dat zelf zou doen.
 *
 * <p>Falen van de opvraging → {@code 502 CONTEXT_UNAVAILABLE} (zelfde
 * gedrag als ai-service); onbekend kind → {@code false} (de service
 * gooit dan {@code 404}, anti-lek-conventie).
 */
@Component
public class HouseholdClient {

    private static final Logger log = LoggerFactory.getLogger(HouseholdClient.class);

    private final RestClient rest;
    private final ObjectMapper json;
    private final String authBaseUrl;

    public HouseholdClient(
            @Value("${recipe.auth-base-url}") String authBaseUrl,
            ObjectMapper json) {
        this.json = json;
        this.authBaseUrl = authBaseUrl.endsWith("/")
                ? authBaseUrl.substring(0, authBaseUrl.length() - 1)
                : authBaseUrl;
        org.springframework.http.client.SimpleClientHttpRequestFactory factory =
                new org.springframework.http.client.SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(Duration.ofSeconds(5));
        factory.setReadTimeout(Duration.ofSeconds(15));
        this.rest = RestClient.builder().requestFactory(factory).build();
    }

    /**
     * {@code true} als {@code childId} een kindprofiel van
     * {@code householdId} is (volgens auth-service).
     */
    public boolean isChildInHousehold(String userId, String householdId, String childId) {
        String body;
        try {
            body = rest.get()
                    .uri(authBaseUrl + "/auth/households/" + householdId + "/children")
                    .header("X-User-Id", userId)
                    .header("X-Household-Id", householdId)
                    .retrieve()
                    .body(String.class);
        } catch (RestClientException ex) {
            log.warn("auth-service onbereikbaar/onleesbaar voor children-lookup", ex);
            throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                    "Het huishouden-overzicht is even niet bereikbaar — probeer het later opnieuw.");
        }
        JsonNode array;
        try {
            array = body == null || body.isBlank() ? null : json.readTree(body);
        } catch (tools.jackson.core.JacksonException ex) {
            log.warn("Onleesbaar antwoord van auth-service", ex);
            throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                    "Het huishouden-overzicht gaf een onherkenbaar antwoord — probeer het later opnieuw.");
        }
        if (array == null || !array.isArray()) {
            throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                    "Het huishouden-overzicht gaf een leeg antwoord — probeer het later opnieuw.");
        }
        Set<String> ids = new HashSet<>();
        for (JsonNode c : array) {
            String id = c.path("childId").asString("");
            if (!id.isBlank()) {
                ids.add(id);
            }
        }
        return ids.contains(childId);
    }
}
