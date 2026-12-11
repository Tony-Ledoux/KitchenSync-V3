package be.kitchensync.auth.web.dto;

import java.time.Instant;

/** Lid in het overzicht van {@code GET /auth/households/{id}/members} (API.md §3). */
public record MemberDto(
        String userId,
        String email,
        String name,
        String role,
        java.util.List<AllergenDto> allergens,
        Instant addedAt
) {
}
