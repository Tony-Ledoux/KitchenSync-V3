package be.kitchensync.planning.web.dto;

import java.util.List;

/**
 * Eén gerangschikt recept (API.md §5): {@code score} = gewogen gemiddelde
 * van de ratings van de aanwezige profielen (verjaardag ×2);
 * {@code null} = geen enkele aanwezige heeft gerateerd (neutraal).
 * {@code warnings} bij een niet-controleerbaar ingrediënt.
 */
public record RankedRecipe(
        String recipeId,
        String name,
        Double score,
        List<String> warnings
) {
}
