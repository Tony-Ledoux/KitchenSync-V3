package be.kitchensync.ai.web.dto;

import java.time.LocalDate;

/**
 * Aanvraag voor {@code POST /ai/suggest-menu} (API.md §8, v0.1.33).
 *
 * <p>Tenancy: de context (profielen, recepten, ratings) wordt server-side
 * opgehaald uit de gateway-headers — de body bevat géén
 * {@code householdId} (AGENTS.md).
 *
 * <p>{@code from} = de eerste dag van de week (ISO-datum, optioneel);
 * {@code null} = eerstvolgende maandag (de planning-service beslist,
 * §5). Vóór v0.1.33 heette dit veld {@code weekFrom} — niet meer geldig.
 */
public record SuggestMenuRequest(
        LocalDate from
) {
}
