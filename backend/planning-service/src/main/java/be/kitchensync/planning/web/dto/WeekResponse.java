package be.kitchensync.planning.web.dto;

import java.time.LocalDate;
import java.util.List;

/** Weekoverzicht (API.md §5): 7 dagen vanaf {@code from}. */
public record WeekResponse(
        LocalDate from,
        List<WeekDayDto> days
) {
}
