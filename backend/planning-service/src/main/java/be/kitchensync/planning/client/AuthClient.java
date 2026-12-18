package be.kitchensync.planning.client;

import be.kitchensync.planning.web.ApiException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;
import org.springframework.web.client.ResourceAccessException;
import org.springframework.web.client.RestClient;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

import java.time.Duration;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;

/**
 * Leden + kindprofielen van het huishouden ophalen uit de
 * auth-service (API.md §3): {@code GET /auth/households/{id}/members}
 * → {@code {members: [...], children: [...]}} — met allergenen,
 * te-voorkomende producten en geboortedatums (v0.1.33).
 *
 * <p>Tenancy: de tenant-headers ({@code X-User-Id}/{@code X-Household-Id})
 * worden doorgegeven; de auth-service filtert zelf op het huishouden
 * (AGENTS.md: tenant-context alleen uit de gateway-headers, hier doorgegeven
 * als intern header-passthrough).
 *
 * <p>De auth-service is hier <b>verplicht</b>: zonder het dieet-profiel
 * mag geen maaltijd gegeneerd of gevalideerd worden (allergenen-safety) →
 * {@code 502 CONTEXT_UNAVAILABLE}.
 */
@Component
public class AuthClient {

    private static final Logger log = LoggerFactory.getLogger(AuthClient.class);

    private final RestClient rest;
    private final ObjectMapper json;
    private final String authBaseUrl;

    public AuthClient(
            @Value("${planning.auth.base-url}") String authBaseUrl,
            ObjectMapper json) {
        this.authBaseUrl = trimTrailingSlash(authBaseUrl);
        this.json = json;
        org.springframework.http.client.SimpleClientHttpRequestFactory factory =
                new org.springframework.http.client.SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(Duration.ofSeconds(5));
        factory.setReadTimeout(Duration.ofSeconds(15));
        this.rest = RestClient.builder().requestFactory(factory).build();
    }

    /** Alle profielen (leden + kinderen) van het huishouden. */
    public List<ProfileView> profiles(String userId, String householdId) {
        JsonNode root = getJson(
                authBaseUrl + "/auth/households/" + householdId + "/members",
                userId, householdId, "leden");
        List<ProfileView> out = new ArrayList<>();
        collectProfiles(root.path("members"), "userId", out);
        collectProfiles(root.path("children"), "childId", out);
        return List.copyOf(out);
    }

    private void collectProfiles(JsonNode array, String idField, List<ProfileView> out) {
        if (!array.isArray()) {
            return;
        }
        for (JsonNode p : array) {
            String id = p.path(idField).asString("");
            if (id.isBlank()) {
                continue;
            }
            out.add(new ProfileView(
                    id,
                    p.path("name").asString(""),
                    parseDate(p.path("birthDate")),
                    stringSet(p.path("allergens")),
                    stringSet(p.path("avoidProducts"))));
        }
    }

    private static LocalDate parseDate(JsonNode n) {
        if (n == null || n.isNull()) {
            return null;
        }
        String s = n.asString("").trim();
        if (s.isEmpty()) {
            return null;
        }
        try {
            return LocalDate.parse(s);
        } catch (Exception e) {
            log.warn("Onherkenbare geboortedatum '{}': negeer", s);
            return null;
        }
    }

    private static Set<String> stringSet(JsonNode array) {
        Set<String> out = new LinkedHashSet<>();
        if (array.isArray()) {
            for (JsonNode v : array) {
                String s = v.asString("").trim();
                if (!s.isEmpty()) {
                    out.add(s);
                }
            }
        }
        return out;
    }

    private JsonNode getJson(String url, String userId, String householdId, String what) {
        try {
            String body = rest.get().uri(url)
                    .header("X-User-Id", userId)
                    .header("X-Household-Id", householdId)
                    .retrieve()
                    .body(String.class);
            if (body == null || body.isBlank()) {
                throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                        "De " + what + "-service gaf een leeg antwoord — probeer het later opnieuw.");
            }
            return json.readTree(body);
        } catch (ApiException e) {
            throw e;
        } catch (org.springframework.web.client.RestClientResponseException e) {
            if (e.getStatusCode().equals(org.springframework.http.HttpStatus.NOT_FOUND)) {
                // 404 van de auth-service = deze user hoort niet bij dit huishouden
                // (anti-lek, AGENTS.md: buiten-je-tenant = 404, nooit 502).
                throw new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Je hebt geen toegang tot dit huishouden.");
            }
            throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                    "De " + what + "-service gaf een onverwacht antwoord — probeer het later opnieuw.");
        } catch (ResourceAccessException e) {
            throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                    "De " + what + "-service is niet bereikbaar — probeer het later opnieuw.");
        } catch (Exception e) {
            throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                    "De " + what + "-service gaf een onherkenbaar antwoord — probeer het later opnieuw.");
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
