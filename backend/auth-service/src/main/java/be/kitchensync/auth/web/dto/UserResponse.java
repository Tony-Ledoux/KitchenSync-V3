package be.kitchensync.auth.web.dto;

import java.util.List;

/** `GET /auth/me` (API.md §3): profiel incl. eigen allergenen. */
public record UserResponse(
        String id,
        String email,
        String name,
        String avatarRef,
        List<AllergenDto> allergens
) {
}
