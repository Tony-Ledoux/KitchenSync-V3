package be.kitchensync.stock.web.dto;

import be.kitchensync.stock.domain.InventoryItem;

import java.time.Instant;
import java.time.LocalDate;

/**
 * API-retour voor één voorraaditem (API.md §6: {@code InventoryItem}).
 *
 * <p>{@code locationId = null} betekent: het item ligt nog in de
 * <b>Inname</b> (staging) — nog geen opslaglocatie toegewezen (v0.1.18).
 *
 * <p>Structuurde hoeveelheid (v0.1.32): {@code quantity} (getal) +
 * {@code unit} (statisch per item); vóór: {@code quantityText} (vrije
 * tekst) + optionele {@code customUnit}.
 */
public record ItemDto(
        String id,
        String householdId,
        String locationId,
        String productId,
        String customName,
        String unit,
        double quantity,
        LocalDate expiresAt,
        ItemSource source,
        Instant createdAt,
        boolean thawed,
        LocalDate openedAt,
        Instant placedAt
) {
    public static ItemDto from(InventoryItem i) {
        return new ItemDto(
                i.getId(),
                i.getHouseholdId(),
                i.getLocationId(),
                i.getProductId(),
                i.getCustomName(),
                i.getUnit(),
                i.getQuantity(),
                i.getExpiresAt(),
                i.getSourceType() == null ? null
                        : new ItemSource(i.getSourceType(), i.getSourceMealId(), i.getSourceRecipeId()),
                i.getCreatedAt(),
                i.isThawed(),
                i.getOpenedAt(),
                i.getPlacedAt());
    }
}
