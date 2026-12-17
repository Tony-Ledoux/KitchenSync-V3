package be.kitchensync.stock.web.dto;

import jakarta.validation.constraints.Positive;

/**
 * Body van {@code POST /stock/inventory/{id}/consume} (API.md §6).
 *
 * <p><b>Wat je gebruikt hebt (v0.1.32):</b> {@code usedQuantity} (getal &gt; 0)
 * + optioneel {@code usedUnit} = de hoeveelheid die <b>weg</b> is (in de
 * statische eenheid van het item; afwijkende eenheid → {@code 400}).
 * De server trekt af: {@code rest = quantity − usedQuantity}.
 *
 * <ul>
 *   <li>Zonder {@code usedQuantity} = <b>volledig</b> verbruiken (item
 *       verdwijnt, 204).</li>
 *   <li>Met {@code usedQuantity} = <b>deels</b> verbruiken: het item krijgt
 *       de rest. {@code rest ≤ 0} = volledig (204); negatieve rest
 *       (meer gebruikt dan er was) → {@code 400 VALIDATION_ERROR}.</li>
 * </ul>
 *
 * <p>Vóór v0.1.32: {@code quantityText} = de overgebleven vrije-tekst-
 * hoeveelheid (de server rekende niet).
 */
public record ConsumeRequest(
        @Positive(message = "Gebruikte hoeveelheid moet groter zijn dan 0.")
        Double usedQuantity,

        String usedUnit
) {
}
