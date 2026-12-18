package be.kitchensync.planning.web.dto;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotEmpty;
import jakarta.validation.constraints.NotNull;

import java.time.LocalDate;
import java.util.List;

/**
 * {@code POST /planning/week-menu/apply} (API.md §5): het 7-daags venster
 * {@code [from … from+6]} atoom vervangen door de meegegeven maaltijden.
 */
public record ApplyWeekMenuRequest(
        @NotNull LocalDate from,
        @NotEmpty @Valid List<ApplyMealEntry> days
) {
}
