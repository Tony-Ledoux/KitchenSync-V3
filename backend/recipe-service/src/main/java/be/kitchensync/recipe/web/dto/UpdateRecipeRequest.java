package be.kitchensync.recipe.web.dto;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Min;

import java.util.List;

/**
 * Aanvraag voor het wijzigen van een <b>huishoud-eigen</b> recept
 * ({@code PATCH /recipes/{id}}, API.md §4).
 *
 * <p>Tri-state conventie (zelfde als {@code PATCH /auth/me} en
 * {@code PATCH /recipes/products}):
 * <ul>
 *   <li>{@code null} = ongewijzigd;</li>
 *   <li>{@code ""} = wissen ({@code description});</li>
 *   <li>leeg {@code List} = wissen alle elementen
 *       ({@code ingredients}, {@code steps});</li>
 *   <li>{@code 0} = wissen ({@code prepMinutes}, {@code cookMinutes});</li>
 *   <li>ongeldige waarde ({@code name} leeg, {@code portions} &lt; 1,
 *       negatieve minuten) = {@code 400 VALIDATION_ERROR}.</li>
 * </ul>
 *
 * <p>De foto-galerij wijzigt men <b>niet</b> via deze endpoint, maar via
 * {@code PUT /recipes/{id}/photos} (één schrijf-pad voor de galerij).
 *
 * <p>Globale recepten zijn alleen-lezen → {@code PATCH} op een globaal recept
 * geeft {@code 404} (uniform met "niet-bestaand", anti-lek, API.md §2).
 */
public record UpdateRecipeRequest(
        /** {@code null} = ongewijzigd; leeg = {@code 400} (naam is verplicht). */
        String name,

        /** {@code null} = ongewijzigd; {@code ""} = wissen. */
        String description,

        /**
         * {@code null} = ongewijzigd; {@code ""} = wissen;
         * onbekende slug = {@code 400 VALIDATION_ERROR}.
         */
        String category,

        /** {@code null} = ongewijzigd; leeg = alle wissen. */
        @Valid List<CreateRecipeRequest.IngredientRequest> ingredients,

        /** {@code null} = ongewijzigd; leeg = alle wissen. */
        List<String> steps,

        /** {@code null} = ongewijzigd; {@code < 1} = {@code 400}. */
        @Min(value = 1, message = "Minimaal 1 portie.")
        Integer portions,

        /** {@code null} = ongewijzigd; {@code 0} = wissen; negatief = {@code 400}. */
        Integer prepMinutes,

        /** {@code null} = ongewijzigd; {@code 0} = wissen; negatief = {@code 400}. */
        Integer cookMinutes
) {
}
