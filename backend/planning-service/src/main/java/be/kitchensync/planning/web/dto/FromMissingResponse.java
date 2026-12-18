package be.kitchensync.planning.web.dto;

import java.util.List;

/**
 * {@code POST /planning/shoppinglist/from-missing} (API.md §5, v0.1.34):
 * de missing-items berekenen én toevoegen aan de lijst.
 * {@code skipped} = het aantal items dat al (ongevinkt) op de lijst
 * stond en daarom niet opnieuw werd toegevoegd.
 */
public record FromMissingResponse(
        List<ShoppingListItemDto> added,
        int skipped
) {
}
