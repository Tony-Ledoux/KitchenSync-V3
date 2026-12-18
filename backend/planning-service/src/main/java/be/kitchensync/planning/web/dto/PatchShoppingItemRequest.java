package be.kitchensync.planning.web.dto;

import jakarta.validation.constraints.Size;

/**
 * {@code PATCH /planning/shoppinglist/{id}} (API.md §5, v0.1.34):
 * alleen meegegeven velden — {@code null} = ongewijzigd.
 *
 * <p>{@code checked: true} vult {@code checkedBy} (de aanroeper);
 * {@code checked: false} wist hem. {@code quantity}/{@code unit} =
 * de nieuwe (optionele) hoeveelheid.
 */
public record PatchShoppingItemRequest(
        @Size(min = 1, max = 100) String name,
        Double quantity,
        @Size(max = 50) String unit,
        Boolean checked
) {
}
