package be.kitchensync.planning.web.dto;

import java.time.LocalDate;
import java.util.List;

/**
 * Weekmenu-voorstel (API.md §5, v0.1.33) — retour van
 * {@code POST /planning/week-menu} én (met per-dag {@code reason}) van
 * {@code POST /ai/suggest-menu}. Niet opgeslagen: de app {@code apply}-t
 * expliciet via {@code POST /planning/week-menu/apply}.
 */
public record WeekMenuProposal(
        LocalDate from,
        long safeCount,
        long excludedCount,
        List<WeekMenuDay> days
) {
}
