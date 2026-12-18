package be.kitchensync.planning.web.dto;

import be.kitchensync.planning.domain.ShoppingListItem;

import java.time.Instant;

/**
 * API-retour voor één boodschappenlijst-item (API.md §5, v0.1.34):
 * het {@code ShoppingListItem}-model 1-op-1.
 */
public record ShoppingListItemDto(
        String id,
        String name,
        Double quantity,
        String unit,
        boolean checked,
        String checkedBy,
        String addedBy,
        Instant createdAt,
        Instant updatedAt
) {
    public static ShoppingListItemDto from(ShoppingListItem i) {
        return new ShoppingListItemDto(
                i.getId(),
                i.getName(),
                i.getQuantity(),
                i.getUnit(),
                i.isChecked(),
                i.getCheckedBy(),
                i.getAddedBy(),
                i.getCreatedAt(),
                i.getUpdatedAt());
    }
}
