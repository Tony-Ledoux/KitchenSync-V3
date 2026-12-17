package be.kitchensync.stock.web.dto;

import jakarta.validation.constraints.NotBlank;

/**
 * Body van {@code POST /stock/inventory/{id}/split} (API.md §6, v0.1.23):
 * een deel van het item afsplitsen als <b>nieuw</b> voorraaditem.
 *
 * <p>De server rekent niet — de client stuurt <b>beide</b> hoeveelheden:
 * {@code originalQuantityText} = wat het originele item (op zijn huidige
 * locatie) krijgt, {@code splitQuantityText} = wat het nieuwe item krijgt
 * (bv. "1 kg" → origineel "750 g" + nieuw "250 g").
 *
 * <ul>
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
        @NotBlank(message = "De overgebleven hoeveelheid van het originele item is verplicht.")
        String originalQuantityText,

        @NotBlank(message = "De af te splitsen hoeveelheid is verplicht.")
        String splitQuantityText,

        String locationId,

        Boolean confirmRefreeze
) {
}
