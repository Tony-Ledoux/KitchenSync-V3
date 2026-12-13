package be.kitchensync.auth.web.dto;

import java.time.LocalDate;
import java.util.List;

/**
 * `GET /auth/me` (API.md §3): profiel incl. allergenen (masterlist-ids)
 * en te vermijden producten (product-ids uit de catalogus, §4, v0.1.16).
 */
public record UserResponse(
        String id,
        String email,
        String name,
        String avatarRef,
        List<String> allergens,
        List<String> avoidProducts,
        LocalDate birthDate
) {
}
