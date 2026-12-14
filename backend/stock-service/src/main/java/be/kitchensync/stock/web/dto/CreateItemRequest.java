package be.kitchensync.stock.web.dto;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;

import java.time.LocalDate;

/**
 * Body van {@code POST /stock/inventory} (API.md §6):
 * {@code {locationId?, productId? | customName? + customUnit?, quantityText, expiresAt?, source?}}.
 *
 * <ul>
 *   <li>{@code locationId} <b>optioneel</b>: afwezig/leeg = het item ligt in
 *       de Inname (staging), bv. net uit de winkel (v0.1.18). Aangegeven moet
 *       het een locatie van dit huishouden zijn, anders 404.</li>
 *   <li>Exact één benaming: {@code productId} <b>of</b> {@code customName}
 *       (de service valideert; de annotations deken alleen de velden).</li>
 *   <li>Geen {@code householdId}: tenancy uitsluitend via de gateway-headers.</li>
 * </ul>
 *
 * <p>Dit endpoint wordt óók intern door planning-service aangeroepen voor
 * restjes (zelfde contract, plus {@code source}).
 */
public record CreateItemRequest(
        String locationId,

        String productId,

        String customName,

        String customUnit,

        @NotBlank(message = "Hoeveelheid is verplicht.")
        String quantityText,

        LocalDate expiresAt,

        @Valid ItemSource source
) {
}
