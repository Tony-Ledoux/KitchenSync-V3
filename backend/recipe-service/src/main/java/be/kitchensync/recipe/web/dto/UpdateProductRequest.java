package be.kitchensync.recipe.web.dto;

import jakarta.validation.Valid;
import be.kitchensync.recipe.domain.LocationType;

import java.util.List;

/**
 * Aanvraag voor het wijzigen van een <b>huishoud-eigen</b> product
 * ({@code PATCH /recipes/products/{id}}, API.md §4).
 *
 * <p>Tri-state conventie (zelfde als {@code PATCH /auth/me}):
 * <ul>
 *   <li>{@code null} = ongewijzigd;</li>
 *   <li>{@code ""} = wissen ({@code name}/{@code unit}/{@code photoRef});</li>
 *   <li>{@code List}/{@code Map} {@code null} = ongewijzigd,
 *       leeg = wissen alle elementen.</li>
 * </ul>
 *
 * <p>Global producten zijn alleen-lezen → {@code PATCH} op een globaal product
 * geeft {@code 404} (uniform met "niet-bestaand", anti-lek, API.md §2).
 */
public record UpdateProductRequest(
        String name,
        String category,
        String unit,
        @Valid List<CreateProductRequest.UnitRequest> units,
        List<String> allergens,
        String photoRef,
        @Valid CreateProductRequest.StorageRequest storage
) {
}
