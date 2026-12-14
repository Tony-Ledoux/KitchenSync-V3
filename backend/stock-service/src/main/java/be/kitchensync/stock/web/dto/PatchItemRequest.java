package be.kitchensync.stock.web.dto;

import java.time.LocalDate;

/**
 * Body van {@code PATCH /stock/inventory/{id}} (API.md §6):
 * aantal/locatie/verval wijzigen. <b>Alleen meegegeven velden</b> worden
 * bijgewerkt — {@code null}/ontbrend = ongewijzigd.
 *
 * <ul>
 *   <li>{@code locationId} = nieuwe locatie (moet van dit huishouden zijn,
 *       anders 404).</li>
 *   <li>{@code staged: true} = item terug naar de Inname
 *       ({@code locationId} wordt {@code null}) — wint van {@code locationId}.</li>
 * </ul>
 */
public record PatchItemRequest(
        String locationId,
        Boolean staged,
        String quantityText,
        LocalDate expiresAt
) {
}
