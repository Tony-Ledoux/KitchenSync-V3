package be.kitchensync.planning.web.dto;

import java.time.LocalDate;
import java.util.List;

/** Retour van {@code POST /planning/week-menu/apply}. */
public record ApplyWeekMenuResponse(
        LocalDate from,
        List<MealDto> meals
) {
}
