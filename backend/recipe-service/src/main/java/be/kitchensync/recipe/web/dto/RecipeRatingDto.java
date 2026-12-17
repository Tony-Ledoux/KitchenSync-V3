package be.kitchensync.recipe.web.dto;

import be.kitchensync.recipe.domain.RecipeRating;

import java.time.Instant;

/**
 * API-retour voor één rating op een recept (API.md §4, v0.1.31).
 *
 * <p>{@code profileId} = vóór wie de rating geldt (user-id of kindprofiel-id);
 * {@code ratedByUserId} = wie hem zette (ook anders bij "namens kind").
 * De app mapt de ids naar namen via het huishoudensleden-overzicht
 * (auth-service) — recipe-service lost ze bewust níét op (loslopende
 * microservices).
 */
public record RecipeRatingDto(
        String id,
        String profileId,
        String ratedByUserId,
        int value,
        String comment,
        Instant updatedAt
) {
    public static RecipeRatingDto from(RecipeRating r) {
        return new RecipeRatingDto(
                r.getId(),
                r.getProfileId(),
                r.getRatedByUserId(),
                r.getValue(),
                r.getComment(),
                r.getUpdatedAt());
    }
}
