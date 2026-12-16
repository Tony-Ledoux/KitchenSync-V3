package be.kitchensync.ai.service;

import be.kitchensync.ai.context.HouseholdContext;
import be.kitchensync.ai.context.ProductInfo;
import be.kitchensync.ai.web.ApiException;
import be.kitchensync.ai.web.dto.RecipeProposal;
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
 * Parse + validatie van het ruwe LLM-antwoord naar een {@link RecipeProposal}
 * (API.md §8). Aparte klasse van de orkestratie en de prompt-opbouw (SRP:
 * veranderingen in het antwoordformaat of de validatieregels raken alleen
 * dit bestand).
 *
 * <p>Veiligheidsregels:
 * <ul>
 *   <li>productId moet uit de catalogus komen; onbekend → moet in newProducts staan;</li>
 *   <li>een te-voorkomend allergeen in een bestaand product → <b>weigeren</b> (502);</li>
 *   <li>newProducts krijgt altijd een geldige categorie-id + opslagvoorstel.</li>
 * </ul>
 *
 * <p>Package-private omdat de unit-tests het rechtstreeks drijven met een
 * valse context (geen echte provider nodig).
 */
final class ProposalParser {

    private static final Set<String> LOCATION_TYPES =
            Set.of("KAST", "IJSKAST", "DIEPVRIEZER", "ANDER");
    private static final int MAX_STEPS = 50;
    private static final int MAX_INGREDIENTS = 50;
    private static final int MAX_NEW_PRODUCTS = 20;

    /** Gedeelde mapper voor het parsen van het LLM-antwoord (herbruikbaar, geen per-call allocatie). */
    private static final ObjectMapper JSON = new ObjectMapper();

    private ProposalParser() {
    }

    /** Het ruwe LLM-antwoord → een gevalideerd {@link RecipeProposal}. */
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
                if (!s.isString()) {
                    continue;
                }
                String t = s.asString().trim();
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
                if (!a.isString()) {
                    continue;
                }
                String slug = a.asString().trim();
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
            String value = e.getValue().isString() ? e.getValue().asString().trim() : "";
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
            return JSON.readTree(candidate);
        } catch (RuntimeException e) {
            throw new IllegalArgumentException("invalid JSON: " + e.getMessage(), e);
        }
    }

    private static String text(JsonNode n, String field) {
        JsonNode v = n.path(field);
        if (v.isString()) {
            return v.asString();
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
        if (v.isString()) {
            try {
                return Double.parseDouble(v.asString().trim().replace(",", "."));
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
        if (v.isString()) {
            try {
                return Math.max(min, Math.min(max, Integer.parseInt(v.asString().trim())));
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
