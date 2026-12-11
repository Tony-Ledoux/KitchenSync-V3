package be.kitchensync.auth.web.dto;

import java.time.Instant;

/** Retour van {@code POST /auth/households/{id}/invitations} (API.md §3). */
public record InvitationResponse(
        String invitationId,
        String email,
        Instant expiresAt
) {
}
