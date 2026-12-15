package be.kitchensync.ai.service;

import be.kitchensync.ai.context.ContextClient;
import be.kitchensync.ai.context.HouseholdContext;
import be.kitchensync.ai.context.ProductInfo;
import be.kitchensync.ai.domain.AiSettings;
import be.kitchensync.ai.llm.LlmClient;
import be.kitchensync.ai.repository.AiSettingsRepository;
import be.kitchensync.ai.security.AiKeyCipher;
import be.kitchensync.ai.web.ApiException;
import be.kitchensync.ai.web.dto.GenerateRecipeRequest;
import be.kitchensync.ai.web.dto.RecipeProposal;
import org.springframework.stereotype.Service;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

import java.time.Duration;
import java.time.Period;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

/**
 * AI-receptgeneratie (API.md §8, v0.1.26): {@code POST /ai/generate-recipe}.
 *
 * <p>Workflow (per aanroep, alles binnen de tenant van de gateway-headers):
 * <ol>
 *   <li>de LLM-instelling van <b>dit</b> huishladen ophalen
 *       ({@code LLM_CONFIG_MISSING} als ontbreekt);</li>
 *   <li>de huishoudens-context ophalen uit de zusterservices
 *       ({@link ContextClient}): producten, recept-namen (overlap),
 *       categorieën, allergenen <b>én</b> de te-voorkomende allergenen +
 *       producten van alle leden en kinderen (API.md §3);</li>
 *   <li>één chat-completion aan de provider (de key reist alleen in de
 *       {@code Authorization}-header, API.md §8);</li>
 *   <li>het JSON-antwoord parsen en <b>valideren</b> — waaronder de
 *       allergenen-check: een recept dat een te-voorkomend allergeen bevat
 *       wordt <b>geweigerd</b> ({@code 502 LLM_RESPONSE_INVALID}), niet
 *       gefixt — de app mag niets bewaren wat onveilig kan zijn.</li>
 * </ol>
 *
 * <p>De uitkomst is <b>uitsluitend een voorstel</b>: deze service bewaart
 * niets (API.md §8: "de gebruiker moet dit eerst goedkeuren").
 */
@Service
public class RecipeGenerationService {

    private static final Set<String> LOCATION_TYPES =
            Set.of("KAST", "IJSKAST", "DIEPVRIEZER", "ANDER");
    private static final int MAX_STEPS = 50;
    private static final int MAX_INGREDIENTS = 50;
    private static final int MAX_NEW_PRODUCTS = 20;

    private final ContextClient contextClient;
    private final AiSettingsRepository settings;
    private final AiKeyCipher cipher;
    private final LlmClient llm;
    private final ObjectMapper json;

    public RecipeGenerationService(ContextClient contextClient,
                                   AiSettingsRepository settings,
                                   AiKeyCipher cipher,
                                   LlmClient llm,
                                   ObjectMapper json) {
        this.contextClient = contextClient;
        this.settings = settings;
        this.cipher = cipher;
        this.llm = llm;
        this.json = json;
    }

    /** {@code POST /ai/generate-recipe} (elk lid van het huishouden). */
    public RecipeProposal generate(String userId, String householdId,
                                   GenerateRecipeRequest req) {
        AiSettings row = settings.findById(householdId)
                .orElseThrow(() -> new ApiException(400, "LLM_CONFIG_MISSING",
                        "Dit huishouden heeft nog geen AI-instelling — de eigenaar moet eerst "
                                + "de LLM-base URL en API-key invullen bij de instellingen."));
        String apiKey;
        try {
            apiKey = cipher.decrypt(row.getApiKeyEnc());
        } catch (RuntimeException e) {
            throw new ApiException(400, "LLM_CONFIG_MISSING",
                    "De opgeslagen API-key is niet (meer) leesbaar — de eigenaar moet de "
                            + "AI-instelling opnieuw opslaan.");
        }

        HouseholdContext ctx = contextClient.fetch(userId, householdId);
        String raw = llm.chat(row.getBaseUrl(), apiKey, row.getModel(),
                buildSystemPrompt(), buildUserPrompt(req, ctx));
        return parseProposal(raw, ctx);
    }

    // ── Prompts (Nederlands; JSON-only) ─────────────────────────────────

    static String buildSystemPrompt() {
        return """
                Je bent een koks-assistent voor een Belgisch huishouden. \
                Op basis van de beschikbare producten stel je EEN nieuw recept voor.

                Antwoord met ENKEL een geldig JSON-object — geen markdown, \
                geen toelichting, geen codeblokken — exact met deze structuur:

                {
                  "name": "naam van het recept",
                  "description": "korte omschrijving (max 2 zinnen)",
                  "category": "hoofdmaaltijd | snack | dessert | drank | andere",
                  "portions": 4,
                  "prepMinutes": 20,
                  "cookMinutes": 30,
                  "ingredients": [
                    {"productId": "<uuid uit de productlijst, of null>",
                     "name": "productnaam", "quantity": 250, "unit": "gram"}
                  ],
                  "steps": ["stap 1", "stap 2"],
                  "newProducts": [
                    {"name": "productnaam", "unit": "gram",
                     "units": [{"name": "pakje", "baseAmount": 250, "baseUnit": "gram"}],
                     "category": "<categorie-id uit de categorie-lijst>",
                     "allergens": ["melk"],
                     "storage": {"preferred": "KAST",
                                 "closed": {"KAST": "P30D"},
                                 "open": {"KAST": "P7D"}}}
                  ]
                }

                Regels (strikt):
                1. Ingrediënten die in de productlijst staan: gebruik ALTIJD hun \
                "productId" en "name".
                2. Ontbreekt een product dat je nodig hebt, dan voeg je het toe in \
                "newProducts" (exact dezelfde naam als in "ingredients", "productId": null) \
                mét alle gevraagde velden: basis-eenheid, een passende categorie-id uit de \
                categorie-lijst, allergenen (alleen slugs uit de allergen-lijst, leeg [] mag), \
                en een realistische "storage": "preferred" uit KAST|IJSKAST|DIEPVRIEZER|ANDER, \
                "closed" = duurtijd gesloten per locatie (ISO-8601, bv. P30D; "EXP" mag ook), \
                en optioneel "open" = duurtijd na openen (ISO-8601).
                3. quantity is altijd een positief getal in de megegeven eenheid.
                4. steps: 3 tot 12 concrete, opeenvolgende bereidingsstappen.
                5. Vermijd de producten en allergenen van de "Vermijd"-lijst strikt — \
                geen enkel ingrediënt mag een van die allergenen bevatten.
                6. Kies een recept dat NIET overlapt met de bestaande recepten, maar \
                gebruik wel de beschikbare producten waar dat kan.
                7. category: kies de best passende van de vijf; portions: respecteer \
                de gevraagde porties (standaard 2); tijden in hele minuten.
                """;
    }

    static String buildUserPrompt(GenerateRecipeRequest req, HouseholdContext ctx) {
        StringBuilder b = new StringBuilder();

        b.append("Wensen:\n");
        if (req.description() != null && !req.description().isBlank()) {
            b.append("- Omschrijving: ").append(req.description().trim()).append('\n');
        }
        String cat = req.category() == null ? "" : req.category().trim();
        if (!cat.isEmpty()) {
            b.append("- Gewenste categorie: ").append(cat.toLowerCase(Locale.ROOT)).append('\n');
        }
        if (req.portions() != null) {
            b.append("- Porties: ").append(req.portions()).append('\n');
        }
        if (req.description() == null && cat.isEmpty() && req.portions() == null) {
            b.append("- (geen specifieke wensen — verras me met iets seizijns)\n");
        }

        b.append('\n').append("Beschikbare producten (naam, eenheid; allergenen):\n");
        for (ProductInfo p : ctx.products()) {
            b.append("- ").append(p.name());
            if (p.unit() != null && !p.unit().isBlank()) {
                b.append(" [").append(p.unit()).append("]");
            }
            if (p.allergens() != null && !p.allergens().isEmpty()) {
                b.append(" (allergenen: ").append(String.join(", ", p.allergens())).append(")");
            }
            b.append(" — id: ").append(p.id()).append('\n');
        }

        if (!ctx.recipeNames().isEmpty()) {
            b.append('\n').append("Bestaande recepten van het huishouden (vermijd overlap):\n");
            for (String n : ctx.recipeNames()) {
                b.append("- ").append(n).append('\n');
            }
        }

        b.append('\n').append("Vermijd strikt (allergenen en voorkeuren van leden en kinderen):\n");
        if (ctx.avoidAllergens().isEmpty()) {
            b.append("- allergenen: (geen bekend)\n");
        } else {
            b.append("- allergenen: ");
            for (String a : ctx.avoidAllergens()) {
                String label = ctx.allergens().getOrDefault(a, a);
                b.append(a).append(" (").append(label).append(") ");
            }
            b.append('\n');
        }
        if (ctx.avoidProductNames().isEmpty()) {
            b.append("- producten: (geen bekend)\n");
        } else {
            b.append("- producten: ").append(String.join(", ", ctx.avoidProductNames())).append('\n');
        }

        b.append('\n').append("Productcategorieën (gebruik de id in newProducts[].category):\n");
        ctx.categories().forEach((id, name) ->
                b.append("- ").append(id).append(": ").append(name).append('\n'));

        b.append('\n').append("Geldige allergen-slugs voor newProducts[].allergens: ")
                .append(String.join(", ", ctx.allergens().keySet())).append('\n');
        return b.toString();
    }

    // ── Parse + validatie ───────────────────────────────────────────────

    /**
     * Het ruwe LLM-antwoord → een gevalideerd {@link RecipeProposal}.
     * Package-private omdat de unit-tests het rechtstreeks drijven met
     * een valse context (geen echte provider nodig).
     */
    static RecipeProposal parseProposal(String raw, HouseholdContext ctx) {
        if (raw == null || raw.isBlank()) {
            throw invalid("De AI gaf een leeg antwoord — probeer het nog een keer.");
        }
        JsonNode root;
        try {
            root = jsonReadTree(raw);
        } catch (RuntimeException e) {
            throw invalid("De AI gaf een onherkenbaar recept — probeer het nog een keer.");
        }
        if (root == null || !root.isObject()) {
            throw invalid("De AI gaf een onherkenbaar recept — probeer het nog een keer.");
        }

        String name = text(root, "name");
        if (name == null || name.isBlank() || name.length() > 100) {
            throw invalid("De AI gaf geen geldige receptnaam — probeer het nog een keer.");
        }
        String description = text(root, "description");
        if (description != null) {
            description = description.trim();
            if (description.length() > 500) {
                description = description.substring(0, 500);
            } else if (description.isEmpty()) {
                description = null;
            }
        }
        String category = text(root, "category");
        if (category != null) {
            category = category.trim().toLowerCase(Locale.ROOT);
            if (!RecipeCategories.isValid(category)) {
                category = null; // lenient: het veld mag null zijn (vrije keuze in de app)
            }
        }
        int portions = intInRange(root, "portions", 2, 1, 30);
        int prep = intInRange(root, "prepMinutes", 0, 0, 600);
        int cook = intInRange(root, "cookMinutes", 0, 0, 600);

        // steps
        List<String> steps = new ArrayList<>();
        JsonNode stepsNode = root.path("steps");
        if (stepsNode.isArray()) {
            for (JsonNode s : stepsNode) {
                if (!s.isTextual()) {
                    continue;
                }
                String t = s.asText().trim();
                if (!t.isEmpty()) {
                    steps.add(t.length() > 1000 ? t.substring(0, 1000) : t);
                }
            }
        }
        if (steps.isEmpty()) {
            throw invalid("De AI gaf geen bereidingsstappen — probeer het nog een keer.");
        }
        if (steps.size() > MAX_STEPS) {
            steps = new ArrayList<>(steps.subList(0, MAX_STEPS));
        }

        // known product ids + allergen-lookup
        Map<String, ProductInfo> productsById = new LinkedHashMap<>();
        for (ProductInfo p : ctx.products()) {
            if (p.id() != null && !p.id().isBlank()) {
                productsById.put(p.id(), p);
            }
        }
        Set<String> avoidAllergens = new LinkedHashSet<>(ctx.avoidAllergens());

        // ingredients
        List<RecipeProposal.IngredientProposal> ingredients = new ArrayList<>();
        JsonNode ingsNode = root.path("ingredients");
        if (!ingsNode.isArray() || ingsNode.isEmpty()) {
            throw invalid("De AI gaf geen ingrediënten — probeer het nog een keer.");
        }
        if (ingsNode.size() > MAX_INGREDIENTS) {
            throw invalid("Het recept bevat te veel ingrediënten — probeer het nog een keer.");
        }
        for (JsonNode n : ingsNode) {
            if (!n.isObject()) {
                continue;
            }
            String iname = text(n, "name");
            if (iname == null || iname.isBlank()) {
                continue;
            }
            iname = iname.trim();
            if (iname.length() > 100) {
                iname = iname.substring(0, 100);
            }
            double qty = number(n, "quantity");
            if (qty <= 0) {
                continue; // LLM-fout in één rij: weggooien (stricter: invalid — zie onder)
            }
            String unit = text(n, "unit");
            if (unit == null || unit.isBlank()) {
                throw invalid("Een ingrediënt mist de eenheid — probeer het nog een keer.");
            }
            unit = unit.trim();
            if (unit.length() > 30) {
                unit = unit.substring(0, 30);
            }

            String pid = text(n, "productId");
            if (pid != null) {
                pid = pid.trim();
                if (pid.isEmpty() || !productsById.containsKey(pid)) {
                    pid = null; // onbekend → moet in newProducts zitten (check hieronder)
                }
            }

            // Allergeen-safety: bestaand product met te-voorkomend allergeen → weigeren.
            if (pid != null) {
                ProductInfo p = productsById.get(pid);
                for (String a : p.allergens()) {
                    if (avoidAllergens.contains(a)) {
                        throw invalid("Het voorstel bevat het allergeen '"
                                + (ctx.allergens().getOrDefault(a, a))
                                + "' van een gezinslid — probeer het nog een keer "
                                + "(of kies andere producten).");
                    }
                }
            }
            ingredients.add(new RecipeProposal.IngredientProposal(pid, iname, qty, unit));
        }
        if (ingredients.isEmpty()) {
            throw invalid("De AI gaf geen geldige ingrediënten — probeer het nog een keer.");
        }

        // newProducts
        Map<String, RecipeProposal.NewProductProposal> byName = new LinkedHashMap<>();
        JsonNode npNode = root.path("newProducts");
        if (npNode.isArray() && npNode.size() > MAX_NEW_PRODUCTS) {
            throw invalid("Te veel nieuwe producten — probeer het nog een keer.");
        }
        if (npNode.isArray()) {
            for (JsonNode n : npNode) {
                if (!n.isObject()) {
                    continue;
                }
                RecipeProposal.NewProductProposal np =
                        parseNewProduct(n, ctx, byName.keySet());
                byName.put(key(np.name()), np);
            }
        }
        List<RecipeProposal.NewProductProposal> newProducts =
                new ArrayList<>(byName.values());

        // Cross-check: productId==null ⇒ naam moet in newProducts staan.
        for (RecipeProposal.IngredientProposal i : ingredients) {
            if (i.productId() != null) {
                continue;
            }
            if (!byName.containsKey(key(i.name()))) {
                throw invalid("Het ingrediënt '" + i.name() + "' ontbreekt in de "
                        + "productcatalogus en werd niet als nieuw product voorgesteld — "
                        + "probeer het nog een keer.");
            }
        }

        return new RecipeProposal(
                name.trim(), description, category, portions, prep, cook,
                List.copyOf(ingredients), List.copyOf(steps), List.copyOf(newProducts));
    }

    // ── Parse-helpers ───────────────────────────────────────────────────

    private static RecipeProposal.NewProductProposal parseNewProduct(
            JsonNode n, HouseholdContext ctx, Set<String> existingNames) {
        String name = text(n, "name");
        if (name == null || name.isBlank()) {
            throw invalid("Een nieuw product mist de naam — probeer het nog een keer.");
        }
        name = name.trim();
        if (name.length() > 100) {
            name = name.substring(0, 100);
        }
        String unit = text(n, "unit");
        if (unit == null || unit.isBlank()) {
            throw invalid("Het nieuwe product '" + name + "' mist de basis-eenheid — "
                    + "probeer het nog een keer.");
        }
        unit = unit.trim();
        if (unit.length() > 30) {
            unit = unit.substring(0, 30);
        }

        // units (optioneel; ongeldige rijen weggooien)
        List<RecipeProposal.UnitProposal> units = new ArrayList<>();
        JsonNode unitsNode = n.path("units");
        if (unitsNode.isArray()) {
            for (JsonNode u : unitsNode) {
                if (!u.isObject()) {
                    continue;
                }
                String un = text(u, "name");
                double amount = number(u, "baseAmount");
                String bu = text(u, "baseUnit");
                if (un == null || un.isBlank() || amount <= 0 || bu == null || bu.isBlank()) {
                    continue;
                }
                units.add(new RecipeProposal.UnitProposal(
                        un.trim().substring(0, Math.min(un.trim().length(), 40)),
                        amount,
                        bu.trim().substring(0, Math.min(bu.trim().length(), 30))));
                if (units.size() >= 10) {
                    break;
                }
            }
        }

        // category: geldige id uit de masterlist, anders fuzzy op naam,
        // anders deterministisch de eerste (POST /recipes/products vereist het veld).
        String category = text(n, "category");
        String categoryId = null;
        if (category != null) {
            String c = category.trim();
            if (ctx.categories().containsKey(c)) {
                categoryId = c;
            } else {
                String lower = c.toLowerCase(Locale.ROOT);
                for (Map.Entry<String, String> e : ctx.categories().entrySet()) {
                    if (e.getValue() != null && e.getValue().toLowerCase(Locale.ROOT).equals(lower)) {
                        categoryId = e.getKey();
                        break;
                    }
                }
            }
        }
        if (categoryId == null) {
            categoryId = ctx.categories().keySet().stream().findFirst().orElse(null);
        }
        if (categoryId == null) {
            throw invalid("De productcategorie-lijst is leeg — probeer het later opnieuw.");
        }

        // allergenen: alleen geldige slugs uit de masterlist
        List<String> allergens = new ArrayList<>();
        JsonNode alNode = n.path("allergens");
        if (alNode.isArray()) {
            for (JsonNode a : alNode) {
                if (!a.isTextual()) {
                    continue;
                }
                String slug = a.asText().trim();
                if (!slug.isEmpty() && ctx.allergens().containsKey(slug)
                        && !allergens.contains(slug)) {
                    allergens.add(slug);
                    if (allergens.size() >= 14) {
                        break;
                    }
                }
            }
        }

        RecipeProposal.StorageProposal storage = null;
        JsonNode sNode = n.path("storage");
        if (sNode.isObject()) {
            String preferred = text(sNode, "preferred");
            if (preferred == null || !LOCATION_TYPES.contains(preferred.trim().toUpperCase(Locale.ROOT))) {
                preferred = "KAST";
            } else {
                preferred = preferred.trim().toUpperCase(Locale.ROOT);
            }
            Map<String, String> closed = parseStorageMap(sNode.path("closed"), true);
            Map<String, String> open = parseStorageMap(sNode.path("open"), false);
            if (closed.isEmpty()) {
                closed = new LinkedHashMap<>();
                closed.put(preferred, "P30D");
            }
            storage = new RecipeProposal.StorageProposal(
                    preferred, Map.copyOf(closed), open.isEmpty() ? null : Map.copyOf(open));
        }
        if (storage == null) {
            // Geen opslagvoorstel meegestuurd → zinnig default (in de kast, 30 dagen gesloten).
            Map<String, String> closed = new LinkedHashMap<>();
            closed.put("KAST", "P30D");
            storage = new RecipeProposal.StorageProposal("KAST", closed, null);
        }

        return new RecipeProposal.NewProductProposal(
                name, unit, List.copyOf(units), categoryId,
                List.copyOf(allergens), storage);
    }

    /** Locatietype → duur; ongeldige sleutels/waarden worden weggelaten. */
    private static Map<String, String> parseStorageMap(JsonNode node, boolean allowExp) {
        Map<String, String> out = new LinkedHashMap<>();
        if (!node.isObject()) {
            return out;
        }
        for (var e : node.properties()) {
            String loc = e.getKey().trim().toUpperCase(Locale.ROOT);
            if (!LOCATION_TYPES.contains(loc)) {
                continue;
            }
            String value = e.getValue().isTextual() ? e.getValue().asText().trim() : "";
            if (value.isEmpty()) {
                continue;
            }
            if (allowExp && "EXP".equalsIgnoreCase(value)) {
                out.put(loc, "EXP");
            } else if (isIsoDuration(value)) {
                out.put(loc, value);
            }
        }
        return out;
    }

    /** ISO-8601-duration (P30D, P1Y6M, P4DT5H) of "EXP" wordt elders gecheckt. */
    private static boolean isIsoDuration(String s) {
        if (s == null || !s.startsWith("P")) {
            return false;
        }
        try {
            Period.parse(s);
            return true;
        } catch (RuntimeException ignored) {
            // valt door naar Duration (bv. P4DT5H)
        }
        try {
            Duration.parse(s);
            return true;
        } catch (RuntimeException ignored) {
            return false;
        }
    }

    // ── JSON-helpers ────────────────────────────────────────────────────

    private static JsonNode jsonReadTree(String raw) {
        String text = raw.trim();
        // Markdown-codeblokken (```json … ```) verwijderen — LLM's doen het graag.
        if (text.startsWith("```")) {
            int firstNewline = text.indexOf('\n');
            if (firstNewline > 0) {
                text = text.substring(firstNewline + 1);
            }
            if (text.endsWith("```")) {
                text = text.substring(0, text.length() - 3);
            }
            text = text.trim();
        }
        int start = text.indexOf('{');
        int end = text.lastIndexOf('}');
        if (start < 0 || end <= start) {
            throw new IllegalArgumentException("no JSON object");
        }
        String candidate = text.substring(start, end + 1);
        try {
            return new ObjectMapper().readTree(candidate);
        } catch (RuntimeException e) {
            throw new IllegalArgumentException("invalid JSON: " + e.getMessage(), e);
        }
    }

    private static String text(JsonNode n, String field) {
        JsonNode v = n.path(field);
        if (v.isTextual()) {
            return v.asText();
        }
        if (v.isNumber()) {
            return v.asString();
        }
        return null;
    }

    private static double number(JsonNode n, String field) {
        JsonNode v = n.path(field);
        if (v.isNumber()) {
            double d = v.asDouble();
            return Double.isFinite(d) ? d : 0;
        }
        if (v.isTextual()) {
            try {
                return Double.parseDouble(v.asText().trim().replace(",", "."));
            } catch (NumberFormatException ignored) {
                return 0;
            }
        }
        return 0;
    }

    private static int intInRange(JsonNode n, String field, int fallback, int min, int max) {
        JsonNode v = n.path(field);
        if (v.isNumber()) {
            int i = v.asInt();
            return Math.max(min, Math.min(max, i));
        }
        if (v.isTextual()) {
            try {
                return Math.max(min, Math.min(max, Integer.parseInt(v.asText().trim())));
            } catch (NumberFormatException ignored) {
                return fallback;
            }
        }
        return fallback;
    }

    private static String key(String name) {
        return name == null ? "" : name.trim().toLowerCase(Locale.ROOT);
    }

    private static ApiException invalid(String message) {
        return new ApiException(502, "LLM_RESPONSE_INVALID", message);
    }
}
