package be.kitchensync.ai.menu;

import java.time.LocalDate;
import java.util.List;

/**
 * Eén dag uit het <b>interne</b> planning-service-antwoord
 * (API.md §5, {@code POST /internal/week-menu}): per dag de volledige,
 * veilig-gefilterde en gescorede kandidatenlijsten (hoogste eerst). De
 * planning-service is de bron van waarheid voor veiligheid — de ai-service
 * rangschikt alleen onder deze opties (API.md §8).
 */
public record InternalMenuDay(
        LocalDate date,
        List<String> birthday,
        boolean birthdayAbsent,
        List<String> present,
        List<String> absent,
        List<Candidate> main,
        List<Candidate> dessert
) {
}
