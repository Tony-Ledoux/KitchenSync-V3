package be.kitchensync.ai.context;

import be.kitchensync.ai.web.ApiException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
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
 * Haalt de huishoudens-context op voor recept-generatie
 * (API.md §8, v0.1.26). Spreidt de lezing over de zusterservices:
 *
 * <ul>
 *   <li><b>auth-service</b> {@code GET /auth/households/{id}/members}
 *       → leden (allergenen + te-venijden-producten) en kindprofielen
 *       (allergenen + te-venijden-producten).</li>
 *   <li><b>recipe-service</b> {@code GET /recipes/products?scope=global|household}
 *       → de beschikbare producten; {@code GET /recipes} → namen van
 *       bestaande recepten (overlap-voorkoming);
 *       {@code GET /recipes/product-categories} → de categorie-masterlist.</li>
 * </ul>
 *
 * <p>Tenancy: de tenant-headers ({@code X-User-Id}/{@code X-Household-Id})
 * worden doorgegeven aan de zusterservices; die filteren zelf op het
 * huishouden (AGENTS.md: tenant-context alleen uit de gateway-headers,
 * hier doorgegeven als intern header-passthrough).
 *
 * <p>Foutafhandeling: een onbereikbare zusterservice →
 * {@code 502 CONTEXT_UNAVAILABLE} (Nederlands, sans-secrets) — de
 * generatie mag niet doorgaan zonder het dieet-profiel (veiligheid:
 * allergenen) en de productcatalogus (kwaliteit).
 */
@Component
public class ContextClient {

    private static final Logger log = LoggerFactory.getLogger(ContextClient.class);
    private static final int PAGE_SIZE = 100;

    private final RestClient rest;
    private final ObjectMapper json;
    private final String recipeBaseUrl;
    private final String authBaseUrl;

    public ContextClient(
            @Value("${ai.recipe-base-url}") String recipeBaseUrl,
            @Value("${ai.auth-base-url}") String authBaseUrl,
            ObjectMapper json) {
        this.recipeBaseUrl = trimTrailingSlash(recipeBaseUrl);
        this.authBaseUrl = trimTrailingSlash(authBaseUrl);
        this.json = json;
        org.springframework.http.client.SimpleClientHttpRequestFactory factory =
                new org.springframework.http.client.SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(Duration.ofSeconds(5));
        factory.setReadTimeout(Duration.ofSeconds(15));
        this.rest = RestClient.builder().requestFactory(factory).build();
    }

    /**
     * Verzamelt de volledige huishoudens-context. Falen van de
     * dieet-profiel- of product-opvraging → {@code 502 CONTEXT_UNAVAILABLE}.
     * De recept-namen zijn best-effort (een lekke opvraging mag de
     * generatie niet blokkeren; overlap-voorkoming is een bonus).
     */
    public HouseholdContext fetch(String userId, String householdId) {
        List<ProductInfo> products = fetchProducts(userId, householdId);
        List<String> recipeNames = fetchRecipeNames(userId, householdId);
        Map<String, String> categories = fetchCategories(userId);
        Map<String, String> allergens = fetchAllergens(userId);

        List<String> avoidAllergens = new ArrayList<>();
        Set<String> avoidProductIds = new LinkedHashSet<>();
        fetchDietProfiles(userId, householdId, avoidAllergens, avoidProductIds);

        Map<String, ProductInfo> byId = new LinkedHashMap<>();
        for (ProductInfo p : products) {
            byId.put(p.id(), p);
        }
        List<String> avoidProductNames = new ArrayList<>();
        for (String pid : avoidProductIds) {
            ProductInfo p = byId.get(pid);
            avoidProductNames.add(p != null ? p.name() : pid);
        }

        return new HouseholdContext(
                products,
                List.copyOf(recipeNames),
                List.copyOf(avoidAllergens),
                List.copyOf(avoidProductNames),
                categories,
                allergens);
    }

    // ── Zusterservice-opvragingen ───────────────────────────────────────

    private List<ProductInfo> fetchProducts(String userId, String householdId) {
        List<ProductInfo> out = new ArrayList<>();
        for (String scope : List.of("global", "household")) {
            int page = 0;
            while (true) {
                String path = "/recipes/products?scope=" + scope
                        + "&page=" + page + "&size=" + PAGE_SIZE;
                JsonNode resp = getJson(recipeBaseUrl + path, userId, householdId, "PRODUCT_CATALOG");
                JsonNode content = resp.path("content");
                if (!content.isArray() || content.isEmpty()) {
                    break;
                }
                for (JsonNode item : content) {
                    out.add(toProductInfo(item));
                }
                if (content.size() < PAGE_SIZE) {
                    break;
                }
                page++;
            }
        }
        // Dedup op id (global + household kunnen theoretisch overlappen).
        Map<String, ProductInfo> byId = new LinkedHashMap<>();
        for (ProductInfo p : out) {
            byId.put(p.id(), p);
        }
        return List.copyOf(byId.values());
    }

    private List<String> fetchRecipeNames(String userId, String householdId) {
        try {
            String path = "/recipes?page=0&size=" + PAGE_SIZE;
            JsonNode page = getJson(recipeBaseUrl + path, userId, householdId, "RECIPES");
            List<String> names = new ArrayList<>();
            for (JsonNode r : page.path("content")) {
                String name = r.path("name").asString("");
                if (!name.isBlank()) {
                    names.add(name);
                }
            }
            return names;
        } catch (ApiException e) {
            // Best-effort: overlap-voorkoming is een bonus, geen vereiste.
            log.warn("Recept-namen niet opvraagbaar (best-effort): {}", e.getMessage());
            return List.of();
        }
    }

    private Map<String, String> fetchCategories(String userId) {
        JsonNode list = getJson(recipeBaseUrl + "/recipes/product-categories",
                userId, null, "CATEGORIES");
        Map<String, String> out = new LinkedHashMap<>();
        for (JsonNode c : list) {
            String id = c.path("id").asString("");
            String name = c.path("name").asString("");
            if (!id.isBlank() && !name.isBlank()) {
                out.put(id, name);
            }
        }
        return out;
    }

    /**
     * Allergen-masterlist (EU-14, API.md §4): {@code slug → naam} — de
     * LLM mag alleen slugs uit deze set gebruiken voor
     * {@code newProducts[].allergens} (validatie bij het parsen).
     */
    private Map<String, String> fetchAllergens(String userId) {
        JsonNode list = getJson(recipeBaseUrl + "/recipes/allergens",
                userId, null, "ALLERGENEN");
        Map<String, String> out = new LinkedHashMap<>();
        for (JsonNode a : list) {
            String id = a.path("id").asString("");
            String name = a.path("name").asString("");
            if (!id.isBlank() && !name.isBlank()) {
                out.put(id, name);
            }
        }
        if (out.isEmpty()) {
            throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                    "De allergen-lijst is leeg of onherkenbaar — probeer het later opnieuw.");
        }
        return out;
    }

    /**
     * Leden + kindprofielen → de unie van allergenen en te-venijden
     * product-ids. De auth-service is hier <b>verplicht</b>: zonder het
     * dieet-profiel mag de generatie niet doorgaan (allergenen-safety).
     */
    private void fetchDietProfiles(String userId, String householdId,
                                   List<String> outAllergens,
                                   Set<String> outProductIds) {
        JsonNode root = getJson(
                authBaseUrl + "/auth/households/" + householdId + "/members",
                userId, householdId, "DIEET_PROFIEL");
        collectDiet(root.path("members"), outAllergens, outProductIds);
        collectDiet(root.path("children"), outAllergens, outProductIds);
    }

    private void collectDiet(JsonNode array, List<String> outAllergens,
                             Set<String> outProductIds) {
        if (!array.isArray()) {
            return;
        }
        for (JsonNode p : array) {
            for (JsonNode a : p.path("allergens")) {
                String slug = a.asString("");
                if (!slug.isBlank()) {
                    outAllergens.add(slug);
                }
            }
            for (JsonNode id : p.path("avoidProducts")) {
                String pid = id.asString("");
                if (!pid.isBlank()) {
                    outProductIds.add(pid);
                }
            }
        }
    }

    // ── Helpers ─────────────────────────────────────────────────────────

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
            throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                    "De " + what + "-service gaf een onherkenbaar antwoord — probeer het later opnieuw.");
        }
    }

    private ProductInfo toProductInfo(JsonNode n) {
        JsonNode storage = n.path("storage");
        ProductInfo.StorageInfo storageInfo = null;
        if (storage.isObject() && storage.hasNonNull("preferred")) {
            storageInfo = new ProductInfo.StorageInfo(
                    storage.path("preferred").asString(),
                    readStringMap(storage.path("closed")),
                    storage.has("open") && storage.path("open").isObject()
                            ? readStringMap(storage.path("open")) : null);
        }
        return new ProductInfo(
                n.path("id").asString(""),
                n.path("name").asString(""),
                n.path("unit").asString(""),
                n.path("category").asString(""),
                readStringList(n.path("allergens")),
                storageInfo);
    }

    private static List<String> readStringList(JsonNode array) {
        List<String> out = new ArrayList<>();
        if (array.isArray()) {
            for (JsonNode v : array) {
                out.add(v.asString());
            }
        }
        return out;
    }

    private static Map<String, String> readStringMap(JsonNode obj) {
        Map<String, String> out = new LinkedHashMap<>();
        if (obj.isObject()) {
            for (var e : obj.properties()) {
                out.put(e.getKey(), e.getValue().asString());
            }
        }
        return out;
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
