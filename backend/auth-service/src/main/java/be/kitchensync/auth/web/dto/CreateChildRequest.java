package be.kitchensync.auth.web.dto;

import jakarta.validation.constraints.NotBlank;

import java.time.LocalDate;
import java.util.List;

/**
 * Body van {@code POST /auth/households/{id}/children} (API.md §3).
 *
 * <p>{@code avoidProducts} (v0.1.22): product-ids uit de productcatalogus
 * (recipe-service, §4); optioneel, default leeg — zelfde conventie als
 * {@code User.avoidProducts} (v0.1.16).
 */
public record CreateChildRequest(
        @NotBlank String name,
        LocalDate birthDate,
        List<String> allergens,
        List<String> avoidProducts
) {
}
