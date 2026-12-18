package be.kitchensync.ai.menu;

import java.time.LocalDate;
import java.util.List;

/**
 * Retour van de planning-service {@code POST /internal/week-menu}
 * (API.md §5): de deterministische motor levert per dag de veilige,
 * gescorede kandidatenlijsten + {@code safeCount}/{@code excludedCount}
 * (unie over alle profielen). De ai-service gebruikt dit als veilige basis
 * en geeft haar {@code MenuProposal}-retour (API.md §8) exact deze vorm
 * terug, aangevuld met per dag een LLM-{@code reason}.
 */
public record InternalMenu(
        LocalDate from,
        long safeCount,
        long excludedCount,
        List<InternalMenuDay> days
) {
}
