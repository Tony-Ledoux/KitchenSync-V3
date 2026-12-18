package be.kitchensync.planning.web.dto;

import java.time.LocalDate;

/**
 * {@code PATCH /planning/meals/{id}} (API.md §5): dag verplaatsen
 * en/of recept wijzigen — alleen meegegeven velden gelden.
 */
public record PatchMealRequest(
        LocalDate date,
        String recipeId
) {
}
