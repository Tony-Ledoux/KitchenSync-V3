package be.kitchensync.auth.web.dto;

import jakarta.validation.constraints.NotBlank;

/**
 * Body van {@code POST /auth/invitations/accept} (API.md §3):
 * {@code password} alleen als de uitnodigings-e-mail nog géén account heeft.
 */
public record AcceptInvitationRequest(
        @NotBlank String invitationToken,
        String password
) {
}
