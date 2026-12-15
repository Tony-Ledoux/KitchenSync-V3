package be.kitchensync.auth.web.dto;

import java.time.LocalDate;
import java.util.List;

/**
 * Kindprofiel (API.md §3 "Kindprofielen") — geen account, geen login.
 *
 * <p>{@code avoidProducts} (v0.1.22): product-ids uit de productcatalogus
 * (recipe-service, §4) die de app voor dit kind moet vermijden — zelfde
 * conventie als {@link UserResponse#avoidProducts()} (altijd een lijst,
 * ook leeg).
 */
public record ChildDto(
        String childId,
        String name,
        LocalDate birthDate,
        List<String> allergens,
        List<String> avoidProducts,
        String scheduleRef
) {
}
