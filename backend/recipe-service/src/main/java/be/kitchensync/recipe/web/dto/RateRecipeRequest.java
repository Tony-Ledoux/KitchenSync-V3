package be.kitchensync.recipe.web.dto;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

/**
 * Aanvraag voor een (upsert van een) rating op een recept
 * ({@code POST /recipes/{id}/ratings}, API.md §4, v0.1.31).
 *
 * <p>{@code value} = 1..5 sterren. {@code comment} is optioneel.
 * {@code forProfileId} = vóór wie de rating geldt: een kindprofiel-id
 * (ouders raten vóór kinderen) óf {@code null}/leeg = vóór de aanroeper
 * zelf (de aanroeper-id komt uit de gateway-header, nooit uit de body).
 *
 * <p>Eén rating per huishouden+recept+profiel: herhaald sturen = upsert
 * (zelfde stem, nieuwe waarde — nooit een tweede record).
 */
public record RateRecipeRequest(
        @NotNull(message = "Rating is verplicht.")
        @Min(value = 1, message = "Minimaal 1 ster.")
        @Max(value = 5, message = "Maximaal 5 sterren.")
        int value,

        @Size(max = 500, message = "Commentaar is te lang (max 500 tekens).")
        String comment,

        @Size(max = 64, message = "Profiel-id is ongeldig.")
        String forProfileId
) {
}
