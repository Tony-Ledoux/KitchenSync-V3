package be.kitchensync.ai.service;

import java.util.List;
import java.util.Map;

/**
 * Vaste recept-categorie-slags (API.md §4, v0.1.31) + hun Nederlandse
 * labels voor de prompt. De slugs zijn identiek aan
 * {@code RecipeCategory} in recipe-service (één bron in het contract).
 *
 * <p>Let op: vóór v0.1.31 waren de 5 slugs
 * {@code hoofdmaaltijd | snack | dessert | drank | andere} geldig;
 * vanaf v0.1.31 zijn ze vervangen door de 8 slugs in {@link #IDS}.
 */
final class RecipeCategories {

    static final List<String> IDS = List.of(
            "ontbijt-brunch",
            "lunch-broodjes",
            "voorgerechten-hapjes",
            "soepen-salades",
            "hoofdgerechten",
            "bijgerechten-sauzen",
            "desserts-gebak",
            "dranken-smoothies");

    static final Map<String, String> LABELS = Map.of(
            "ontbijt-brunch", "Ontbijt & Brunch",
            "lunch-broodjes", "Lunch & Broodjes",
            "voorgerechten-hapjes", "Voorgerechten & Hapjes",
            "soepen-salades", "Soepen & Salades",
            "hoofdgerechten", "Hoofdgerechten",
            "bijgerechten-sauzen", "Bijgerechten & Sauzen",
            "desserts-gebak", "Desserts & Gebak",
            "dranken-smoothies", "Dranken & Smoothies");

    private RecipeCategories() {
    }

    static boolean isValid(String slug) {
        return slug != null && IDS.contains(slug.trim().toLowerCase());
    }

    static String normalize(String slug) {
        return slug.trim().toLowerCase();
    }
}
