package be.kitchensync.planning.web.dto;

import java.time.LocalDate;
import java.util.List;

/**
 * Eén dag van het weekoverzicht (API.md §5): {@code main}/{@code dessert}
 * = de geplande {@code Meal} of {@code null}; {@code birthday} = de
 * profielen met verjaardag op die dag; {@code birthdayAbsent} =
 * minstens één jarige staat die dag afwezig; {@code present} = alle
 * profielen minus afwezig.
 */
public record WeekDayDto(
        LocalDate date,
        MealDto main,
        MealDto dessert,
        List<String> birthday,
        boolean birthdayAbsent,
        List<String> present,
        List<String> absent
) {
}
