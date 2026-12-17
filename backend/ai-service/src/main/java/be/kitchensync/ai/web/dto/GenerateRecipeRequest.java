package be.kitchensync.ai.web.dto;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.Size;

/**
 * Aanvraag voor {@code POST /ai/generate-recipe} (API.md §8, v0.1.26).
 *
 * <p>Tenancy: de context (producten, eigen recepten) wordt server-side
 * opgehaald uit de gateway-headers — de body bevat géén
 * {@code householdId} (AGENTS.md).
 */
public record GenerateRecipeRequest(

        /** Vrije omschrijving (bv. "vlot iets met restjes uit de kast"). */
        @Size(max = 500, message = "Omschrijving is te lang (max 500 tekens).")
        String description,

        /**
         * Wenselijke categorie — één van de vaste recept-categorie-slags
         * (API.md §4: ontbijt-brunch, lunch-broodjes, voorgerechten-hapjes,
         * soepen-salades, hoofdgerechten, bijgerechten-sauzen, desserts-gebak,
         * dranken-smoothies);
         * {@code null} = "overal geschikt".
         */
        String category,

        /** Gewenste porties (1–30); {@code null} = de LLM kiest. */
        @Min(value = 1, message = "Minimaal 1 portie.")
        @Max(value = 30, message = "Maximaal 30 porties.")
        Integer portions
) {
}
