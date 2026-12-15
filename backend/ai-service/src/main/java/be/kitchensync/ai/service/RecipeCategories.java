package be.kitchensync.ai.service;

import java.util.List;
import java.util.Map;

/**
 * Vaste recept-categorie-slags (API.md §4, v0.1.26) + hun Nederlandse
 * labels voor de prompt. De slugs zijn identiek aan
 * {@code RecipeCategory} in recipe-service (één bron in het contract).
 */
final class RecipeCategories {

    static final List<String> IDS = List.of(
            "hoofdmaaltijd", "snack", "dessert", "drank", "andere");

    static final Map<String, String> LABELS = Map.of(
            "hoofdmaaltijd", "hoofdmaaltijd",
            "snack", "snack",
            "dessert", "dessert",
            "drank", "drank",
            "andere", "overig (bijv. soep, brood, snacks)");

    private RecipeCategories() {
    }

    static boolean isValid(String slug) {
        return slug != null && IDS.contains(slug.trim().toLowerCase());
    }

    static String normalize(String slug) {
        return slug.trim().toLowerCase();
    }
}
