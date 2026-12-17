package be.kitchensync.recipe.domain;

import java.util.List;

/**
 * Vaste geregelde-categorie-slags voor recepten (API.md §4, v0.1.26;
 * de 8 hoofdcategorieën vanaf v0.1.31).
 *
 * <p>Bewuste uitzondering op de §1-UUID-conventie (zelfde rationale als
 * de allergen-slugs): een kleine, vaste, mensleesbare set — de app toont
 * per slug een Nederlands label en filtert op de slug. Onbekende slugs worden
 * bij het schrijven verworpen met {@code 400 VALIDATION_ERROR};
 * {@code null} op een recept = niet gecategoriseerd (vrije tekst).
 *
 * <p>Vóór v0.1.31: 5 slugs ({@code hoofdmaaltijd, snack, dessert, drank,
 * andere}) — de dev-database wordt gewist, er is géén migratie.
 */
public final class RecipeCategory {

    public static final List<String> IDS = List.of(
            "ontbijt-brunch",
            "lunch-broodjes",
            "voorgerechten-hapjes",
            "soepen-salades",
            "hoofdgerechten",
            "bijgerechten-sauzen",
            "desserts-gebak",
            "dranken-smoothies");

    private RecipeCategory() {
    }

    /** `true` = geldige slug (case-insensitief). */
    public static boolean isValid(String slug) {
        if (slug == null) {
            return false;
        }
        String s = slug.trim().toLowerCase();
        return IDS.contains(s);
    }

    /** Genormaliseerde (kleine) vorm van een geldige slug. */
    public static String normalize(String slug) {
        return slug.trim().toLowerCase();
    }
}
