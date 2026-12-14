package be.kitchensync.stock.web.dto;

import be.kitchensync.stock.domain.ItemSourceType;

/**
 * Herkomst van een voorraaditem (API.md §6: {@code InventoryItem.source}):
 * {@code null} of {@code {type: PREPARED_MEAL, mealId, recipeId}}.
 */
public record ItemSource(
        ItemSourceType type,
        String mealId,
        String recipeId
) {
}
