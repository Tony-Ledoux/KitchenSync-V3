package be.kitchensync.ai.menu;

import be.kitchensync.ai.web.ApiException;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.MediaType;
import org.springframework.stereotype.Component;
import org.springframework.web.client.ResourceAccessException;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientResponseException;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.json.JsonMapper;

import java.time.Duration;
import java.time.LocalDate;

/**
 * Dunne client naar de planning-service (API.md §5) voor
 * {@code POST /ai/suggest-menu} (API.md §8, v0.1.33).
 *
 * <p>De planning-service is de <b>bron van waarheid voor veiligheid</b>:
 * ze filtert strikt op allergenen én te-voorkomende producten van de
 * <i>aanwezige</i> profielen per dag, en levert per dag de veilige,
 * gescorede kandidatenlijsten. De ai-service rangschikt alleen onder die
 * opties — ze mag nooit zelf over veiligheid beslissen (AGENTS.md).
 *
 * <p>Tenancy: de tenant-headers ({@code X-User-Id}/{@code X-Household-Id})
 * worden doorgegeven; de planning-service filtert zelf op het huishouden.
 *
 * <p>Foutafhandeling: een onbereikbare / falende planning-service →
 * {@code 502 CONTEXT_UNAVAILABLE} (Nederlands, sans-secrets) — de
 * AI-weekmenu kan niet doorgaan zonder de veilige kandidatenlijsten.
 */
@Component
public class PlanningMenuClient {

    private final RestClient rest;
    private final JsonMapper json;
    private final String planningBaseUrl;

    public PlanningMenuClient(@Value("${ai.planning-base-url}") String planningBaseUrl,
                              ObjectMapper json) {
        this.planningBaseUrl = trimTrailingSlash(planningBaseUrl);
        this.json = (JsonMapper) json;
        org.springframework.http.client.SimpleClientHttpRequestFactory factory =
                new org.springframework.http.client.SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(Duration.ofSeconds(5));
        factory.setReadTimeout(Duration.ofSeconds(20));
        this.rest = RestClient.builder().requestFactory(factory).build();
    }

    /**
     * {@code POST /internal/week-menu} → de veilige, gescorede
     * per-dag-kandidatenlijsten. {@code from} = eerste dag van de week
     * ({@code null} = eerstvolgende maandag, planning-service beslist).
     *
     * @throws ApiException {@code 502 CONTEXT_UNAVAILABLE} bij onbereikbaarheid
     *                      of een leeg / onherkenbaar antwoord.
     */
    public InternalMenu weekMenu(String userId, String householdId, LocalDate from) {
        String body;
        if (from == null) {
            body = "{}";
        } else {
            body = "{\"from\":\"" + from + "\"}";
        }
        String resp;
        try {
            resp = rest.post()
                    .uri(planningBaseUrl + "/internal/week-menu")
                    .contentType(MediaType.APPLICATION_JSON)
                    .header("X-User-Id", userId)
                    .header("X-Household-Id", householdId)
                    .body(body)
                    .retrieve()
                    .body(String.class);
        } catch (ResourceAccessException e) {
            throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                    "De planning-service is niet bereikbaar — probeer het later opnieuw.");
        } catch (RestClientResponseException e) {
            // 404 (gebruiker hoort niet bij het huishouden) of 5xx — geen
            // veilig weekmenu zonder de kandidatenlijsten.
            throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                    "De planning-service gaf een fout — probeer het later opnieuw.");
        } catch (Exception e) {
            throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                    "De planning-service gaf een onherkenbaar antwoord — probeer het later opnieuw.");
        }
        if (resp == null || resp.isBlank()) {
            throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                    "De planning-service gaf een leeg antwoord — probeer het later opnieuw.");
        }
        try {
            return json.readValue(resp, InternalMenu.class);
        } catch (Exception e) {
            throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                    "De planning-service gaf een onherkenbaar antwoord — probeer het later opnieuw.");
        }
    }

    private static String trimTrailingSlash(String s) {
        if (s == null) {
            return "";
        }
        String t = s.trim();
        while (t.endsWith("/")) {
            t = t.substring(0, t.length() - 1);
        }
        return t;
    }
}
