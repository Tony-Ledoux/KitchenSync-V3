package be.kitchensync.auth.web.dto;

import java.time.Instant;

/** Openstaande uitnodiging (API.md §3: {@code GET /auth/households/{id}/invitations}). */
public record InvitationDto(
        String invitationId,
        String email,
        String note,
        Instant createdAt,
        Instant expiresAt
) {
}
