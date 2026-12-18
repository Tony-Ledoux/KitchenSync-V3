package be.kitchensync.planning.client;

import be.kitchensync.planning.web.ApiException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.stereotype.Component;
import org.springframework.web.client.ResourceAccessException;
import org.springframework.web.client.RestClient;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

import java.time.Duration;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Recepten, ratings en product-allergenen ophalen uit de
 * recipe-service (API.md §4).
 *
 * <p>Tenancy: de tenant-headers ({@code X-User-Id}/{@code X-Household-Id})
 * worden doorgegeven; de recipe-service filtert zelf op het huishouden
 * (eigen recepten + globale catalogus; andermans recept = 404).
 *
 * <p>Fouten: onbereikbare/unleesbare recipe-service →
 * {@code 502 CONTEXT_UNAVAILABLE}; een specifiek recept buiten dit
 * huishouden → {@code 404 RESOURCE_NOT_FOUND} (API.md §5).
 */
@Component
public class RecipeClient {

    private static final Logger log = LoggerFactory.getLogger(RecipeClient.class);
    private static final int PAGE_SIZE = 100;

    private final RestClient rest;
    private final ObjectMapper json;
    private final String recipeBaseUrl;

    public RecipeClient(
            @Value("${planning.recipe.base-url}") String recipeBaseUrl,
            ObjectMapper json) {
        this.recipeBaseUrl = trimTrailingSlash(recipeBaseUrl);
        this.json = json;
        org.springframework.http.client.SimpleClientHttpRequestFactory factory =
                new org.springframework.http.client.SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(Duration.ofSeconds(5));
        factory.setReadTimeout(Duration.ofSeconds(15));
        this.rest = RestClient.builder().requestFactory(factory).build();
    }

    /**
     * Alle kandidaat-recepten: de recepten van <b>dit</b> huishouden
     * ({@code GET /recipes}) <b>plus</b> de globale catalogus
     * ({@code GET /recipes/catalog}).
     */
    public List<RecipeInfo> candidates(String userId, String householdId) {
        List<RecipeInfo> out = new ArrayList<>();
        Map<String, RecipeInfo> byId = new LinkedHashMap<>();
        collectPage(userId, householdId, "/recipes", byId);
        collectPage(userId, null, "/recipes/catalog", byId);
        out.addAll(byId.values());
        return List.copyOf(out);
    }

    private void collectPage(String userId, String householdId, String path,
                             Map<String, RecipeInfo> byId) {
        int page = 0;
        while (true) {
            String url = recipeBaseUrl + path
                    + "?page=" + page + "&size=" + PAGE_SIZE;
            JsonNode resp = getJson(url, userId, householdId, "recepten");
            JsonNode content = resp.path("content");
            if (content.isArray()) {
                for (JsonNode r : content) {
                    RecipeInfo info = toRecipeInfo(r);
                    if (info != null) {
                        byId.put(info.id(), info);
                    }
                }
            }
            int totalPages = resp.path("totalPages").asInt(1);
            if (page + 1 >= totalPages || !content.isArray() || content.isEmpty()) {
                break;
            }
            page++;
        }
    }

    /** productId → naam (v0.1.34: missing-items tonen de productnaam). */
    public Map<String, String> productNames(String userId, String householdId) {
        Map<String, String> out = new LinkedHashMap<>();
        for (String scope : List.of("global", "household")) {
            int page = 0;
            while (true) {
                String url = recipeBaseUrl + "/recipes/products"
                        + "?scope=" + scope + "&page=" + page + "&size=" + PAGE_SIZE;
                JsonNode resp = getJson(url, userId, householdId, "productcatalogus");
                JsonNode content = resp.path("content");
                if (!content.isArray()) {
                    break;
                }
                for (JsonNode p : content) {
                    String id = p.path("id").asString("");
                    String name = p.path("name").asString("");
                    if (!id.isBlank() && !name.isBlank()) {
                        out.put(id, name);
                    }
                }
                int totalPages = resp.path("totalPages").asInt(1);
                if (page + 1 >= totalPages || content.size() < PAGE_SIZE) {
                    break;
                }
                page++;
            }
        }
        return out;
    }

    /** productId → allergen-slugs (v0.1.33: basis voor de strikte filter). */
    public Map<String, Set<String>> productAllergens(String userId, String householdId) {
        Map<String, Set<String>> out = new LinkedHashMap<>();
        for (String scope : List.of("global", "household")) {
            int page = 0;
            while (true) {
                String url = recipeBaseUrl + "/recipes/products"
                        + "?scope=" + scope + "&page=" + page + "&size=" + PAGE_SIZE;
                JsonNode resp = getJson(url, userId, householdId, "productcatalogus");
                JsonNode content = resp.path("content");
                if (!content.isArray()) {
                    break;
                }
                for (JsonNode p : content) {
                    String id = p.path("id").asString("");
                    if (!id.isBlank()) {
                        out.put(id, stringSet(p.path("allergens")));
                    }
                }
                int totalPages = resp.path("totalPages").asInt(1);
                if (page + 1 >= totalPages || content.size() < PAGE_SIZE) {
                    break;
                }
                page++;
            }
        }
        return out;
    }

    /** Alle ratings van dit huishouden op één recept (API.md §4). */
    public List<Rating> ratings(String userId, String householdId, String recipeId) {
        JsonNode array = getJson(recipeBaseUrl + "/recipes/" + recipeId + "/ratings",
                userId, householdId, "recept-ratings");
        List<Rating> out = new ArrayList<>();
        if (array.isArray()) {
            for (JsonNode r : array) {
                String profileId = r.path("profileId").asString("");
                if (profileId.isBlank()) {
                    continue;
                }
                out.add(new Rating(profileId, r.path("value").asInt(0)));
            }
        }
        return List.copyOf(out);
    }

    /**
     * Eén recept valideren voor het plannen (API.md §5): het recept moet
     * van <b>dit</b> huishouden óf globaal zijn. Retour = de naam
     * (snapshot voor {@code Meal.recipeSnapshotName}).
     *
     * <ul>
     *   <li>recept buiten dit huishouden / niet-bestand → 404</li>
     *   <li>recipe-service onbereikbaar → 502</li>
     * </ul>
     */
    public String requireRecipeName(String userId, String householdId, String recipeId) {
        try {
            String url = recipeBaseUrl + "/recipes/" + recipeId;
            // retrieve() gooit op 4xx/5xx (RestClientResponseException) —
            // die vangen we hier af: 404 = recept buiten dit huishouden
            // (anti-lek per recipe-service), 5xx = onbereikbare/upstream-fout.
            String body = rest.get().uri(url)
                    .header("X-User-Id", userId)
                    .header("X-Household-Id", householdId)
                    .retrieve()
                    .body(String.class);
            if (body == null || body.isBlank()) {
                throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                        "De receptservice gaf een leeg antwoord — probeer het later opnieuw.");
            }
            JsonNode recipe = json.readTree(body);
            String name = recipe.path("name").asString("").trim();
            if (name.isEmpty()) {
                throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                        "De receptservice gaf een onherkenbaar antwoord — probeer het later opnieuw.");
            }
            return name;
        } catch (ApiException e) {
            throw e;
        } catch (org.springframework.web.client.RestClientResponseException e) {
            if (e.getStatusCode().equals(HttpStatus.NOT_FOUND)) {
                throw new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Dat recept bestaat niet of hoort niet bij dit huishouden.");
            }
            throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                    "De receptservice gaf een onverwacht antwoord — probeer het later opnieuw.");
        } catch (ResourceAccessException e) {
            throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                    "De receptservice is niet bereikbaar — probeer het later opnieuw.");
        } catch (Exception e) {
            throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                    "De receptservice gaf een onherkenbaar antwoord — probeer het later opnieuw.");
        }
    }

    private RecipeInfo toRecipeInfo(JsonNode n) {
        String id = n.path("id").asString("");
        if (id.isBlank()) {
            return null;
        }
        List<RecipeInfo.Ingredient> ingredients = new ArrayList<>();
        JsonNode list = n.path("ingredients");
        if (list.isArray()) {
            for (JsonNode i : list) {
                String productId = i.path("productId").asString("");
                ingredients.add(new RecipeInfo.Ingredient(
                        productId.isEmpty() ? null : productId,
                        i.path("customName").asString(null),
                        i.path("quantity").asDouble(0),
                        i.path("unit").asString(null)));
            }
        }
        String category = n.path("category").asString("");
        return new RecipeInfo(id, n.path("name").asString(""),
                category.isEmpty() ? null : category, List.copyOf(ingredients));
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
            var req = rest.get().uri(url).header("X-User-Id", userId);
            if (householdId != null) {
                req = req.header("X-Household-Id", householdId);
            }
            String body = req.retrieve().body(String.class);
            if (body == null || body.isBlank()) {
                throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                        "De " + what + "-service gaf een leeg antwoord — probeer het later opnieuw.");
            }
            return json.readTree(body);
        } catch (ApiException e) {
            throw e;
        } catch (ResourceAccessException e) {
            throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                    "De " + what + "-service is niet bereikbaar — probeer het later opnieuw.");
        } catch (Exception e) {
            log.warn("{}-opvraging faalde: {}", what, e.getMessage());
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
