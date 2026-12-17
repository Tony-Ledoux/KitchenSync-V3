package be.kitchensync.stock.web.dto;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;

import java.time.LocalDate;

/**
 * Body van {@code POST /stock/inventory} (API.md §6):
 * {@code {locationId?, productId? | customName?, quantity, unit, expiresAt?, source?}}.
 *
 * <ul>
 *   <li>{@code locationId} <b>optioneel</b>: afwezig/leeg = het item ligt in
 *       de Inname (staging), bv. net uit de winkel (v0.1.18). Aangegeven moet
 *       het een locatie van dit huishouden zijn, anders 404.</li>
 *   <li>Exact één benaming: {@code productId} <b>of</b> {@code customName}
 *       (de service valideert; de annotations deken alleen de velden).</li>
 *   <li>Geen {@code householdId}: tenancy uitsluitend via de gateway-headers.</li>
 *   <li><b>Structuurde hoeveelheid (v0.1.32):</b> {@code quantity} (getal &gt; 0)
 *       + {@code unit} (statisch per item — de basis-eenheid van het product
 *       of de eenheid van het eigen item). Vóór: vrije tekst {@code quantityText}
 *       + optionele {@code customUnit} — dev-database gewist, géén migratie.</li>
 *   <li>{@code thawed} / {@code openedAt} (v0.1.23, optioneel): vooraangeven
 *       bij import; afwezig = respectievelijk {@code false} / nog niet geopend.</li>
 *   <li>Restjes-default (v0.1.23): {@code source.type = PREPARED_MEAL} én
 *       {@code expiresAt} afwezig → de service vult vandaag +
 *       {@code stock.leftovers-default-days} (dev: 3) in.</li>
 * </ul>
 *
 * <p>Dit endpoint wordt óók intern door planning-service aangeroepen voor
 * restjes (zelfde contract, plus {@code source}).
 */
public record CreateItemRequest(
        String locationId,

        String productId,

        String customName,

        @NotNull(message = "Hoeveelheid is verplicht.")
        @Positive(message = "Hoeveelheid moet groter zijn dan 0.")
        Double quantity,

        @NotBlank(message = "Eenheid is verplicht (bv. gram, stuk, liter).")
        String unit,

        LocalDate expiresAt,

        @Valid ItemSource source,

        Boolean thawed,

        LocalDate openedAt
) {
}
