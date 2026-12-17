package be.kitchensync.stock.web.dto;

import java.time.LocalDate;

/**
 * Body van {@code PATCH /stock/inventory/{id}} (API.md §6):
 * aantal/locatie/verval/thaw- en open-status wijzigen. <b>Alleen
 * meegegeven velden</b> worden bijgewerkt — {@code null}/ontbrend = ongewijzigd.
 *
 * <ul>
 *   <li>{@code locationId} = nieuwe locatie (moet van dit huishouden zijn,
 *       anders 404).</li>
 *   <li>{@code staged: true} = item terug naar de Inname
 *       ({@code locationId} wordt {@code null}) — wint van {@code locationId}.</li>
 *   <li>{@code quantity} (v0.1.32): de <b>nieuwe totale</b> hoeveelheid (getal
 *       &gt; 0) in de <b>statische eenheid van het item</b> — de eenheid zelf
 *       wijzigt hier niet (statisch per item; vóór: vrije tekst
 *       {@code quantityText}).</li>
 *   <li>{@code thawed} (v0.1.23): user-override van de ontdooide-status
 *       (tri-state: {@code null} = ongewijzigd, {@code true}/{@code false} = instellen).</li>
 *   <li>{@code openedAt} (v0.1.23): de dag waarop het product geopend is
 *       (eenrichting: geopend is geopend).</li>
 *   <li>{@code confirmRefreeze} (v0.1.23): bevestiging voor de refreeze-regel.
 *       Verplaatsen <b>naar</b> een {@code DIEPVRIEZER}-locatie terwijl het
 *       item {@code thawed} is, wordt anders afgewezen met
 *       {@code 409 REFREEZE_CONFIRMATION_REQUIRED} (ontdooide producten
 *       mogen niet opnieuw worden bevrozen).</li>
 * </ul>
 */
public record PatchItemRequest(
        String locationId,
        Boolean staged,
        Double quantity,
        LocalDate expiresAt,
        Boolean thawed,
        LocalDate openedAt,
        Boolean confirmRefreeze
) {
}
