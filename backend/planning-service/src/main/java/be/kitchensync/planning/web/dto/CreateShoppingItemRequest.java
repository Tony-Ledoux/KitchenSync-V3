package be.kitchensync.planning.web.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

/**
 * {@code POST /planning/shoppinglist} (API.md §5, v0.1.34):
 * {@code {name, quantity?, unit?}}. {@code quantity} zonder {@code unit}
 * → {@code 400 VALIDATION_ERROR} (check in de service).
 */
public record CreateShoppingItemRequest(
        @NotBlank @Size(min = 1, max = 100) String name,
        Double quantity,
        @Size(max = 50) String unit
) {
}
