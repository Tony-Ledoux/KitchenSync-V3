package be.kitchensync.recipe.domain;

import java.util.List;

/**
 * Vaste geregelde-categorie-slags voor recepten (API.md §4, v0.1.26).
 *
 * <p>Bewuste uitzondering op de §1-UUID-conventie (zelfde rationale als
 * de allergen-slugs): een kleine, vaste, mensleesbare set — de app toont
 * per slug een Nederlands label en filtert op de slug. Onbekende slugs worden
 * bij het schrijven verworpen met {@code 400 VALIDATION_ERROR};
 * {@code null} op een recept = niet gecategoriseerd (vrije tekst).
 */
public final class RecipeCategory {

    public static final List<String> IDS = List.of(
            "hoofdmaaltijd", "snack", "dessert", "drank", "andere");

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
