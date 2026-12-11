package be.kitchensync.auth.web.dto;

import jakarta.validation.constraints.NotBlank;

import java.time.LocalDate;
import java.util.List;

/** Body van {@code POST /auth/households/{id}/children} (API.md §3). */
public record CreateChildRequest(
        @NotBlank String name,
        LocalDate birthDate,
        List<AllergenDto> allergens
) {
}
