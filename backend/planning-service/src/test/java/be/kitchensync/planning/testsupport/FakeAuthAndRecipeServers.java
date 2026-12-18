package be.kitchensync.planning.testsupport;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;

import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Canned HTTP-antwoorden voor de zusterservices in de planning-service
 * integratie-tests (echte Postgres via Testcontainers; auth/recipe zijn
 * fake, omdat die hier niet het onderwerp zijn).
 *
 * <p>Huishoudens:
 * <ul>
 *   <li><b>h-1</b> = Tom (gluten-allergie, avoid pesto, jarig 12-06) +
 *       Sara (jarig 10-06) + kind Finn (noten-allergie); bezit de recepten;</li>
 *   <li><b>h-2</b> = Mia, vermijdt álle catalogus-producten → alleen het
 *       niet-controleerbare recept is veilig;</li>
 *   <li><b>h-3</b> = Nils, geen profiel en <b>geen</b> recepten → geen
 *       kandidaten, dus elke dag {@code main: null};</li>
 *   <li>onbekend huishouden → 404 (anti-lek, als de auth-service zou doen).</li>
 * </ul>
 */
public final class FakeAuthAndRecipeServers {

    private FakeAuthAndRecipeServers() {
    }

    public static final int AUTH_PORT = startAuth();
    public static final int RECIPE_PORT = startRecipe();
    public static final int STOCK_PORT = startStock();

    private static int startAuth() {
        try {
            HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
            server.createContext("/", FakeAuthAndRecipeServers::handleAuth);
            server.start();
            return server.getAddress().getPort();
        } catch (IOException e) {
            throw new IllegalStateException("Fake auth-server starten", e);
        }
    }

    private static int startRecipe() {
        try {
            HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
            server.createContext("/", FakeAuthAndRecipeServers::handleRecipe);
            server.start();
            return server.getAddress().getPort();
        } catch (IOException e) {
            throw new IllegalStateException("Fake recipe-server starten", e);
        }
    }

    private static int startStock() {
        try {
            HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
            server.createContext("/", FakeAuthAndRecipeServers::handleStock);
            server.start();
            return server.getAddress().getPort();
        } catch (IOException e) {
            throw new IllegalStateException("Fake stock-server starten", e);
        }
    }

    // ── auth-service: GET /auth/households/{id}/members ───────────────

    private static final Map<String, String> MEMBERS = Map.of(
            "h-1", """
                    {"members":[
                      {"userId":"u-1","email":"tom@x.be","name":"Tom","role":"OWNER",
                       "allergens":["gluten"],"avoidProducts":["prod-pesto"],
                       "birthDate":"1990-06-12","addedAt":"2026-01-01T00:00:00Z"},
                      {"userId":"u-2","email":"sara@x.be","name":"Sara","role":"MEMBER",
                       "allergens":[],"avoidProducts":[],
                       "birthDate":"1990-06-10","addedAt":"2026-01-01T00:00:00Z"}],
                     "children":[
                      {"childId":"c-1","name":"Finn","birthDate":"2021-01-15",
                       "allergens":["noten"],"avoidProducts":[],"scheduleRef":null}]}
                    """,
            "h-2", """
                    {"members":[
                      {"userId":"u-9","email":"mia@x.be","name":"Mia","role":"OWNER",
                       "allergens":[],
                       "avoidProducts":["prod-kip","prod-pesto","prod-noten","prod-fruits"],
                       "birthDate":null,"addedAt":"2026-01-01T00:00:00Z"}],
                     "children":[]}
                    """,
            "h-3", """
                    {"members":[
                      {"userId":"u-7","email":"nils@x.be","name":"Nils","role":"OWNER",
                       "allergens":[],"avoidProducts":[],
                       "birthDate":null,"addedAt":"2026-01-01T00:00:00Z"}],
                     "children":[]}
                    """);

    private static void handleAuth(HttpExchange ex) {
        String path = ex.getRequestURI().getPath();
        // GET /auth/households/{h}/members
        if (ex.getRequestMethod().equals("GET") && path.matches("/auth/households/.+/members")) {
            String household = ex.getRequestHeaders().getFirst("X-Household-Id");
            if (household == null) {
                household = path.split("/")[3];
            }
            String body = MEMBERS.get(household);
            if (body == null) {
                respond(ex, 404,
                        "{\"code\":\"RESOURCE_NOT_FOUND\",\"message\":\"Niet gevonden.\"}");
            } else {
                respond(ex, 200, body);
            }
            return;
        }
        respond(ex, 404, "{\"code\":\"RESOURCE_NOT_FOUND\",\"message\":\"Niet gevonden.\"}");
    }

    // ── recipe-service ─────────────────────────────────────────────────

    private static final String RECIPES_H1 = """
            {"content":[
              {"id":"r-kip","name":"Gedempte kippendijen","category":"hoofdgerechten",
               "ingredients":[{"productId":"prod-kip","quantity":2.0,"unit":"kg"}]},
              {"id":"r-pesto","name":"Pasta met pesto","category":"hoofdgerechten",
               "ingredients":[{"productId":"prod-pesto","quantity":0.2,"unit":"kg"}]},
              {"id":"r-noten","name":"Notenstoofpot","category":"hoofdgerechten",
               "ingredients":[{"productId":"prod-noten","quantity":0.3,"unit":"kg"}]},
              {"id":"r-veggie","name":"Veggie-pan","category":"hoofdgerechten",
               "ingredients":[{"customName":"verse kruiden","quantity":1.0,"unit":"bos"}]},
              {"id":"r-taart","name":"Verjaardagstaart","category":"desserts-gebak",
               "ingredients":[{"productId":"prod-fruits","quantity":0.5,"unit":"kg"}]},
              {"id":"r-soep","name":"Kippensoep","category":"soepen",
               "ingredients":[{"productId":"prod-kip","quantity":0.5,"unit":"kg"}]}],"totalPages":1}
            """;

    // h-2 (Mia): 5 recepten die elk een door haar vermeden product bevatten
    // + r-veggie, wijs enige customName (niet controleerbaar) → veilig.
    private static final String RECIPES_H2 = """
            {"content":[
              {"id":"r-kip","name":"Gedempte kippendijen","category":"hoofdgerechten",
               "ingredients":[{"productId":"prod-kip","quantity":2.0,"unit":"kg"}]},
              {"id":"r-soep","name":"Kippensoep","category":"soepen",
               "ingredients":[{"productId":"prod-kip","quantity":0.5,"unit":"kg"}]},
              {"id":"r-pesto","name":"Pasta met pesto","category":"hoofdgerechten",
               "ingredients":[{"productId":"prod-pesto","quantity":0.2,"unit":"kg"}]},
              {"id":"r-noten","name":"Notenstoofpot","category":"hoofdgerechten",
               "ingredients":[{"productId":"prod-noten","quantity":0.3,"unit":"kg"}]},
              {"id":"r-taart","name":"Verjaardagstaart","category":"desserts-gebak",
               "ingredients":[{"productId":"prod-fruits","quantity":0.5,"unit":"kg"}]},
              {"id":"r-veggie","name":"Veggie-pan","category":"hoofdgerechten",
               "ingredients":[{"customName":"verse kruiden","quantity":1.0,"unit":"bos"}]}],"totalPages":1}
            """;

    private static final String PRODUCTS = """
            {"content":[
              {"id":"prod-kip","name":"Kip","allergens":[]},
              {"id":"prod-pesto","name":"Pesto","allergens":["gluten"]},
              {"id":"prod-noten","name":"Noten","allergens":["noten"]},
              {"id":"prod-fruits","name":"Fruit","allergens":[]}],"totalPages":1}
            """;

    private static final Map<String, String> RATINGS_H1 = Map.of(
            // Tom (u-1) favoriet = r-veggie (5) en min favoriet = r-kip (1);
            // Sara (u-2) en Finn (c-1) precies tegengesteld (kip 5, veggie 2).
            // Gewoon gemiddelde: r-kip (1+5+5)/3 = 3.7 > r-veggie (5+2+2)/3 = 3.0.
            // Op Tom's verjaardag (×2): r-veggie (10+2+2)/4 = 3.5 > r-kip
            // (2+5+5)/4 = 3.0 → de rangschikking draait om.
            "r-kip", """
                    [{"id":"rt-1","profileId":"u-1","ratedByUserId":"u-1","value":1,"comment":null,"updatedAt":"2026-01-01T00:00:00Z"},
                     {"id":"rt-2","profileId":"u-2","ratedByUserId":"u-2","value":5,"comment":null,"updatedAt":"2026-01-01T00:00:00Z"},
                     {"id":"rt-3","profileId":"c-1","ratedByUserId":"u-1","value":5,"comment":null,"updatedAt":"2026-01-01T00:00:00Z"}]
                    """,
            "r-veggie", """
                    [{"id":"rt-4","profileId":"u-1","ratedByUserId":"u-1","value":5,"comment":null,"updatedAt":"2026-01-01T00:00:00Z"},
                     {"id":"rt-5","profileId":"u-2","ratedByUserId":"u-2","value":2,"comment":null,"updatedAt":"2026-01-01T00:00:00Z"},
                     {"id":"rt-6","profileId":"c-1","ratedByUserId":"u-2","value":2,"comment":null,"updatedAt":"2026-01-01T00:00:00Z"}]
                    """);

    private static void handleRecipe(HttpExchange ex) {
        if (!ex.getRequestMethod().equals("GET")) {
            respond(ex, 405, "{\"code\":\"VALIDATION_ERROR\",\"message\":\"Foute methode.\"}");
            return;
        }
        String path = ex.getRequestURI().getPath();
        String query = ex.getRequestURI().getRawQuery() == null ? "" : ex.getRequestURI().getRawQuery();
        String household = ex.getRequestHeaders().getFirst("X-Household-Id");

        // GET /recipes (eigen recepten, per huishouden)
        if (path.equals("/recipes")) {
            String recipes = switch (household == null ? "" : household) {
                case "h-1" -> RECIPES_H1;
                case "h-2" -> RECIPES_H2;
                default -> "{\"content\":[],\"totalPages\":1}";
            };
            respond(ex, 200, recipes);
            return;
        }
        // GET /recipes/catalog
        if (path.equals("/recipes/catalog")) {
            respond(ex, 200, "{\"content\":[],\"totalPages\":0}");
            return;
        }
        // GET /recipes/products?scope=global|household
        if (path.equals("/recipes/products")) {
            boolean global = query.contains("scope=global");
            respond(ex, 200, global ? PRODUCTS : "{\"content\":[],\"totalPages\":1}");
            return;
        }
        // GET /recipes/{id}/ratings
        if (path.matches("/recipes/.+/ratings")) {
            String id = path.split("/")[2];
            String ratings = RATINGS_H1.get(id);
            respond(ex, 200, ratings != null ? ratings : "[]");
            return;
        }
        // GET /recipes/{id}
        if (path.matches("/recipes/.+")) {
            String id = path.split("/")[2];
            String name = switch (id) {
                case "r-kip" -> "Gedempte kippendijen";
                case "r-pesto" -> "Pasta met pesto";
                case "r-noten" -> "Notenstoofpot";
                case "r-veggie" -> "Veggie-pan";
                case "r-taart" -> "Verjaardagstaart";
                case "r-soep" -> "Kippensoep";
                default -> null;
            };
            if (name == null) {
                respond(ex, 404,
                        "{\"code\":\"RESOURCE_NOT_FOUND\",\"message\":\"Niet gevonden.\"}");
            } else {
                respond(ex, 200, "{\"id\":\"" + id + "\",\"name\":\"" + name + "\"}");
            }
            return;
        }
        respond(ex, 404, "{\"code\":\"RESOURCE_NOT_FOUND\",\"message\":\"Niet gevonden.\"}");
    }

    // ── stock-service: GET /stock/inventory (v0.1.34: missing-items) ──

    // h-1 heeft 1,0 kg kip in huis: r-kip (2,0 kg) → tekort 1,0 kg "Kip";
    // r-soep (0,5 kg) → tekort 0,5. Alles anders ontbreekt volledig.
    private static final Map<String, String> INVENTORY = Map.of(
            "h-1", """
                    [{"productId":"prod-kip","unit":"kg","quantity":1.0}]
                    """,
            "h-2", "[]");

    private static void handleStock(HttpExchange ex) {
        String path = ex.getRequestURI().getPath();
        if (ex.getRequestMethod().equals("GET") && path.equals("/stock/inventory")) {
            String household = ex.getRequestHeaders().getFirst("X-Household-Id");
            String body = INVENTORY.get(household);
            if (body == null) {
                // Onbekend huishouden = 404 (zoals de echte stock-service).
                respond(ex, 404,
                        "{\"code\":\"RESOURCE_NOT_FOUND\",\"message\":\"Niet gevonden.\"}");
            } else {
                respond(ex, 200, body);
            }
            return;
        }
        respond(ex, 404, "{\"code\":\"RESOURCE_NOT_FOUND\",\"message\":\"Niet gevonden.\"}");
    }

    private static void respond(HttpExchange ex, int status, String body) {
        try {
            byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
            ex.getResponseHeaders().set("Content-Type", "application/json");
            ex.sendResponseHeaders(status, bytes.length);
            try (OutputStream os = ex.getResponseBody()) {
                os.write(bytes);
            }
        } catch (IOException e) {
            throw new RuntimeException(e);
        } finally {
            ex.close();
        }
    }
}
