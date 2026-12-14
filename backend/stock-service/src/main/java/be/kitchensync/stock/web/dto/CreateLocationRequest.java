package be.kitchensync.stock.web.dto;

import be.kitchensync.stock.domain.LocationType;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;

/**
 * Body van {@code POST /stock/locations} (API.md §6):
 * {@code {type, name, physicalLocation}}.
 *
 * <ul>
 *   <li>{@code type} — het soort toestel (ijskast, vriezer, kast, …).</li>
 *   <li>{@code name} — de naam van het toestel ("koelkast", "vriezer", …).</li>
 *   <li>{@code physicalLocation} — de fysieke ruimte ("keuken", "gang", …).
 *       Samen met {@code name} vormt dit de unieke identiteit in het
 *       huishouden (v0.1.19).</li>
 * </ul>
 *
 * <p>Geen {@code householdId}: de tenant-context komt uitsluitend uit de
 * gateway-header {@code X-Household-Id} (AGENTS.md).
 */
public record CreateLocationRequest(
        @NotNull(message = "Type is verplicht.")
        LocationType type,

        @NotBlank(message = "Naam is verplicht.")
        String name,

        @NotBlank(message = "Fysieke locatie (ruimte) is verplicht.")
        String physicalLocation
) {
}
