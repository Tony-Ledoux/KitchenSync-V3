package be.kitchensync.stock.web.dto;

import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;

/**
 * Body van {@code POST /stock/inventory/{id}/split} (API.md §6, v0.1.23;
 * structuurde hoeveelheid v0.1.32): een deel van het item afsplitsen als
 * <b>nieuw</b> voorraaditem.
 *
 * <p>De server <b>trekt af</b> (v0.1.32): {@code splitQuantity} = wat het
 * <b>nieuwe</b> item krijgt (bv. 250 g uit 1 kg → nieuw 250 g, origineel
 * 750 g). De nieuwe {@code rest = quantity − splitQuantity} moet &gt; 0 —
 * een volledige verplaatsing (rest = 0) hoort bij {@code PATCH}.
 * Vóór v0.1.32: de client stuurde beide vrije-tekst-hoeveelheden
 * ({@code originalQuantityText} + {@code splitQuantityText}).
 *
 * <ul>
 *   <li>{@code splitUnit} (optioneel) = eenheid van het stuk; afwijkend van
 *       de statische eenheid van het item → {@code 400} (statische eenheid
 *       per item, v0.1.32).</li>
 *   <li>{@code locationId} (optioneel) = opslaglocatie van het <b>nieuwe</b>
 *       item; afwezig = Inname. Moet van dit huishouden zijn, anders 404.
 *       Het <b>originele</b> item blijft op z'n locatie.</li>
 *   <li>Ontdooien: het nieuwe item is {@code thawed} als het origineel dat
 *       al was, óf het stuk uit een {@code DIEPVRIEZER}-locatie gehaald is
 *       en níét terug in een vriezer gaat.</li>
 *   <li>{@code confirmRefreeze}: zie {@link PatchItemRequest} — geldt voor
 *       de plaatsing van het nieuwe item.</li>
 * </ul>
 */
public record SplitRequest(
        @NotNull(message = "De af te splitsen hoeveelheid is verplicht.")
        @Positive(message = "De af te splitsen hoeveelheid moet groter zijn dan 0.")
        Double splitQuantity,

        String splitUnit,

        String locationId,

        Boolean confirmRefreeze
) {
}
