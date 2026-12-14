package be.kitchensync.stock.web.dto;

import be.kitchensync.stock.domain.LocationType;

/**
 * Body van {@code PATCH /stock/locations/{id}} (API.md §6):
 * <b>alleen meegegeven velden</b> worden bijgewerkt — {@code null} = ongewijzigd.
 */
public record PatchLocationRequest(
        String name,
        LocationType type,
        String physicalLocation
) {
}
