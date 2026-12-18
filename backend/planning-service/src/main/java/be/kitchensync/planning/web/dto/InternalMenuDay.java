package be.kitchensync.planning.web.dto;

import java.time.LocalDate;
import java.util.List;

/**
 * Eén dag van het <b>interne</b> weekmenu-antwoord (API.md §5, v0.1.33):
 * per dag de volledige, veilig-gefilterde en gescorede kandidatenlijsten
 * (hoogste eerst) zodat de LLM uitsluitend onder de veilige opties kiest.
 */
public record InternalMenuDay(
        LocalDate date,
        List<String> birthday,
        boolean birthdayAbsent,
        List<String> present,
        List<String> absent,
        List<RankedRecipe> main,
        List<RankedRecipe> dessert
) {
}
