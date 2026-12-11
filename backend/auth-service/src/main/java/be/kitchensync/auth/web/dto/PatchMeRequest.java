package be.kitchensync.auth.web.dto;

import jakarta.validation.constraints.Email;

import java.util.List;

/** `PATCH /auth/me` — alleen opgegeven velden worden gewijzigd. */
public record PatchMeRequest(
        String name,
        @Email String email,
        String avatarRef,
        List<AllergenDto> allergens
) {
}
