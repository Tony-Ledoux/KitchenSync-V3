package be.kitchensync.stock.web.dto;

import be.kitchensync.stock.domain.StorageLocation;

import java.time.Instant;

/**
 * API-retour voor één opslaglocatie (API.md §6: {@code StorageLocation}).
 *
 * <p>{@code householdId} wordt teruggeechoot (de frontend slaat het op,
 * stuurt het zelf nooit mee — tenancy komt uit de gateway-headers).
 */
public record LocationDto(
        String id,
        String householdId,
        String type,
        String name,
        String physicalLocation,
        Instant createdAt
) {
    public static LocationDto from(StorageLocation l) {
        return new LocationDto(
                l.getId(),
                l.getHouseholdId(),
                l.getType().name(),
                l.getName(),
                l.getPhysicalLocation(),
                l.getCreatedAt());
    }
}
