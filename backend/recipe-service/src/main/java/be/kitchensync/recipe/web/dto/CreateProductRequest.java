package be.kitchensync.recipe.web.dto;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import be.kitchensync.recipe.domain.LocationType;

import java.util.List;
import java.util.Map;

/**
 * Aanvraag voor een nieuw <b>huishoud-eigen</b> product
 * ({@code POST /recipes/products}, API.md §4).
 *
 * <p>{@code householdId} komt <b>alleen</b> uit de gateway-header
 * ({@code X-Household-Id}) — nooit uit de body (AGENTS.md).
 *
 * <p>Global producten worden <b>niet</b> via deze route aangemaakt
 * (die zijn ge-seed, alleen-lezen).
 */
public record CreateProductRequest(
        @NotBlank(message = "Naam is verplicht.")
        String name,

        @NotNull(message = "Categorie is verplicht.")
        String category,

        @NotBlank(message = "Eenheid is verplicht.")
        String unit,

        @Valid List<UnitRequest> units,

        List<String> allergens,

        String photoRef,

        @Valid StorageRequest storage
) {

    /** Eenheidsoptie met conversie naar de basis-eenheid. */
    public record UnitRequest(
            @NotBlank(message = "Eenheidsnaam is verplicht.")
            String name,
            @NotNull(message = "baseAmount is verplicht.")
            Double baseAmount,
            @NotBlank(message = "baseUnit is verplicht.")
            String baseUnit
    ) {
    }

    /** Opslagregels (optioneel per deel). */
    public record StorageRequest(
            @NotNull(message = "preferred is verplicht.")
            LocationType preferred,

            /** Gesloten: locatie → "EXP" of ISO-8601-duration. */
            Map<LocationType, String> closed,

            /** Open: locatie → ISO-8601-duration (optioneel; product mag géén open-toestand hebben). */
            Map<LocationType, String> open
    ) {
    }
}
