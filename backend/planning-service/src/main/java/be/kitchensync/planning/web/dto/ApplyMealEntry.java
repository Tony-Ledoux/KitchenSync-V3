package be.kitchensync.planning.web.dto;

import java.time.LocalDate;

/**
 * Eén maaltijd in een {@code apply}-aanroep (API.md §5):
 * {@code date} moet in het venster {@code [from … from+6]} liggen.
 */
public record ApplyMealEntry(
        LocalDate date,
        String recipeId,
        String type
) {
}
