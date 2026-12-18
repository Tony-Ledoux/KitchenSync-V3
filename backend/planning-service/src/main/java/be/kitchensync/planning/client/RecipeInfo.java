package be.kitchensync.planning.client;

import java.util.List;
import java.util.Set;

/**
 * Recept zoals de planning het nodig heeft (API.md §4): id, naam,
 * categorie-slug en de ingrediënten.
 *
 * <p>Ingrediënt (v0.1.34): {@code productId} óf {@code customName},
 * plus de structuurde hoeveelheid ({@code quantity} + {@code unit},
 * §6-conventie v0.1.32) die de missing-items-berekening (§5) nodig heeft
 * om voorraad af te trekken.
 */
public record RecipeInfo(
        String id,
        String name,
        String category,
        List<Ingredient> ingredients
) {
    public record Ingredient(
            String productId,
            String customName,
            double quantity,
            String unit
    ) {
    }
}
