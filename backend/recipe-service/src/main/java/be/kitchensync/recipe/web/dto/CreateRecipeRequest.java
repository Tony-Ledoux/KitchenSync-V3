package be.kitchensync.recipe.web.dto;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;

import java.util.List;

/**
 * Aanvraag voor een nieuw <b>huishoud-eigen</b> recept
 * ({@code POST /recipes}, API.md §4).
 *
 * <p>{@code householdId} komt <b>alleen</b> uit de gateway-header
 * ({@code X-Household-Id}) — nooit uit de body (AGENTS.md). Zonder
 * huishouden-header = {@code 401 UNAUTHENTICATED} (lid-only endpoint).
 *
 * <p>De <b>foto-galerij zit niet in deze body</b>: die wordt na aanmaak
 * bijgewerkt via {@code PUT /recipes/{id}/photos} (één schrijf-pad voor de
 * galerij; de upload zelf verloopt via file-service, scope {@code recipes}).
 *
 * <p>{@code originRecipeId} ontbreekt hier eveneens — die wordt uitsluitend
 * gezet door de fork-endpoint.
 */
public record CreateRecipeRequest(
        @NotBlank(message = "Naam is verplicht.")
        String name,

        String description,

        /**
         * Geregelde categorie (API.md §4, v0.1.26): één van de
         * {@code RecipeCategory}-slugs (bv. {@code hoofdmaaltijd});
         * {@code null}/leeg = niet gecategoriseerd. Onbekende slug →
         * {@code 400 VALIDATION_ERROR} (service-check).
         */
        String category,

        @Valid List<IngredientRequest> ingredients,

        List<String> steps,

        @NotNull(message = "Porties zijn verplicht.")
        @Min(value = 1, message = "Minimaal 1 portie.")
        Integer portions,

        @Min(value = 1, message = "Minimaal 1 minuut.")
        Integer prepMinutes,

        @Min(value = 1, message = "Minimaal 1 minuut.")
        Integer cookMinutes
) {

    /**
     * Ingrediënt (API.md §4): product uit de catalogus ({@code productId})
     * óf vrije naam ({@code customName}) — <b>één van de twee is verplicht</b>
     * (controle in de service; {@code quantity} &gt; 0 en {@code unit} ook).
     */
    public record IngredientRequest(
            String productId,
            String customName,
            @NotNull(message = "Hoeveelheid is verplicht.")
            @Positive(message = "Hoeveelheid moet groter zijn dan 0.")
            Double quantity,
            @NotBlank(message = "Eenheid is verplicht.")
            String unit
    ) {
    }
}
