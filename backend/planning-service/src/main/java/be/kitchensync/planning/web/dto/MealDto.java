package be.kitchensync.planning.web.dto;

import be.kitchensync.planning.domain.Meal;

import java.time.Instant;
import java.time.LocalDate;

/** Geplande maaltijd (API.md §5, v0.1.33). */
public record MealDto(
        String id,
        LocalDate date,
        String recipeId,
        String recipeSnapshotName,
        String type,
        Instant createdAt,
        Instant updatedAt
) {
    public static MealDto from(Meal m) {
        return new MealDto(
                m.getId(),
                m.getDate(),
                m.getRecipeId(),
                m.getRecipeSnapshotName(),
                m.getType().name(),
                m.getCreatedAt(),
                m.getUpdatedAt());
    }
}
