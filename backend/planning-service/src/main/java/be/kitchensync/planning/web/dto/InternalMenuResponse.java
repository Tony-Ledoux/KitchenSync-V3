package be.kitchensync.planning.web.dto;

import java.time.LocalDate;
import java.util.List;

/**
 * Retour van {@code POST /internal/week-menu} (API.md §5): per dag de
 * kandidatenlijsten + {@code safeCount}/{@code excludedCount} (zelfde
 * unie-over-alle-profielen-begrip als {@link WeekMenuProposal}) zodat de
 * ai-service haar {@code WeekMenuProposal}-retour (API.md §8) exact even
 * van vorm kan maken.
 */
public record InternalMenuResponse(
        LocalDate from,
        long safeCount,
        long excludedCount,
        List<InternalMenuDay> days
) {
}
