package be.kitchensync.planning.web.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;

import java.time.LocalDate;

/** {@code POST /planning/meals} (API.md §5): {@code {date, recipeId, type}}. */
public record CreateMealRequest(
        @NotNull LocalDate date,
        @NotBlank String recipeId,
        @NotNull String type
) {
}
