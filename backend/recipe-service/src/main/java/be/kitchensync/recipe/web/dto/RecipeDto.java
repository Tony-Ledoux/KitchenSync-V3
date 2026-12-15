package be.kitchensync.recipe.web.dto;

import be.kitchensync.recipe.domain.Recipe;

import java.time.Instant;
import java.util.List;

/**
 * API-retour voor één recept (API.md §4).
 *
 * <p>Volgorde/structuur volgt het {@code Recipe}-domeinmodel.
 * Optionele delen ({@code description}, {@code category}, {@code photoRefs},
 * {@code mainPhotoRef}, {@code portions}, {@code prepMinutes},
 * {@code cookMinutes}, {@code originRecipeId}) zijn {@code null}
 * wanneer afwezig.
 */
public record RecipeDto(
        String id,
        boolean global,
        String householdId,
        String name,
        String description,
        String category,
        List<PhotoDto> photoRefs,
        String mainPhotoRef,
        List<IngredientDto> ingredients,
        List<String> steps,
        Integer portions,
        Integer prepMinutes,
        Integer cookMinutes,
        String originRecipeId,
        Instant createdAt,
        Instant updatedAt
) {

    public record PhotoDto(String ref, Instant createdAt) {
    }

    public record IngredientDto(String productId, String customName,
                                double quantity, String unit) {
    }

    public static RecipeDto from(Recipe r) {
        List<PhotoDto> photos = r.getPhotoRefs() == null
                ? List.of()
                : r.getPhotoRefs().stream()
                        .map(p -> new PhotoDto(p.getRef(), p.getCreatedAt()))
                        .toList();
        List<IngredientDto> ingredients = r.getIngredients() == null
                ? List.of()
                : r.getIngredients().stream()
                        .map(i -> new IngredientDto(i.getProductId(), i.getCustomName(),
                                i.getQuantity(), i.getUnit()))
                        .toList();
        List<String> steps = r.getSteps() == null ? List.of() : List.copyOf(r.getSteps());
        return new RecipeDto(
                r.getId(),
                r.getHouseholdId() == null,
                r.getHouseholdId(),
                r.getName(),
                r.getDescription(),
                r.getCategory(),
                photos,
                r.getMainPhotoRef(),
                ingredients,
                steps,
                r.getPortions(),
                r.getPrepMinutes(),
                r.getCookMinutes(),
                r.getOriginRecipeId(),
                r.getCreatedAt(),
                r.getUpdatedAt());
    }
}
