package be.kitchensync.planning.web.dto;

import java.time.LocalDate;
import java.util.List;

/**
 * {@code GET /planning/missing-items?from=} (API.md §5, v0.1.34):
 * de tekorten over het 7-daags venster.
 *
 * <p>{@code unavailable = true} als de voorraad óf de recepten niet te
 * raadplegen waren (502-equivalent): {@code items} is dan leeg en de
 * app toont een hint in plaats van "niets ontbreekt".
 */
public record MissingItemsResponse(
        LocalDate from,
        int mealsCount,
        List<MissingItemEntry> items,
        boolean unavailable
) {
}
