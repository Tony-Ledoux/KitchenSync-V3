package be.kitchensync.planning.web.dto;

import java.time.LocalDate;

/**
 * {@code POST /planning/week-menu} (API.md §5): {@code {from?}} —
 * default = eerstvolgende maandag.
 */
public record GenerateWeekMenuRequest(
        LocalDate from
) {
}
