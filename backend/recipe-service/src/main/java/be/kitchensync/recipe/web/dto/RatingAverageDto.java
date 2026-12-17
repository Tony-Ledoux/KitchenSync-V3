package be.kitchensync.recipe.web.dto;

/**
 * Gemiddelde huishoudensrating voor één recept (API.md §4, v0.1.31):
 * {@code average} = gemiddelde van alle ratingen in het huishouden
 * (afgerond op 1 decimaal), {@code count} = aantal ratingen (0 = nog
 * niemand heeft gerate).
 */
public record RatingAverageDto(double average, int count) {
}
