package be.kitchensync.recipe.web.dto;

import be.kitchensync.recipe.domain.Product;
import be.kitchensync.recipe.domain.LocationType;

import java.util.List;
import java.util.Map;

/**
 * API-retour voor één product (API.md §4).
 *
 * <p>Volgorde/structuur volgt het {@code Product}-domeinmodel.
 * {@code units} en {@code storageRules} zijn optioneel (absent → null).
 */
public record ProductDto(
        String id,
        boolean global,
        String householdId,
        String name,
        String category,
        String unit,
        List<UnitDto> units,
        List<String> allergens,
        String photoRef,
        StorageDto storage,
        boolean deleted
) {

    public record UnitDto(String name, double baseAmount, String baseUnit) {
    }

    public record StorageDto(
            LocationType preferred,
            Map<LocationType, String> closed,
            Map<LocationType, String> open
    ) {
    }

    public static ProductDto from(Product p) {
        List<UnitDto> units = p.getUnits() == null
                ? null
                : p.getUnits().stream()
                        .map(u -> new UnitDto(u.getName(), u.getBaseAmount(), u.getBaseUnit()))
                        .toList();
        StorageDto storage = p.getStorageRules() == null ? null
                : new StorageDto(
                        p.getStorageRules().getPreferred(),
                        p.getStorageRules().getClosed(),
                        p.getStorageRules().getOpen());
        return new ProductDto(
                p.getId(),
                p.getHouseholdId() == null,
                p.getHouseholdId(),
                p.getName(),
                p.getCategory(),
                p.getUnit(),
                units,
                p.getAllergens() == null ? List.of() : List.copyOf(p.getAllergens()),
                p.getPhotoRef(),
                storage,
                p.getDeletedAt() != null
        );
    }
}
