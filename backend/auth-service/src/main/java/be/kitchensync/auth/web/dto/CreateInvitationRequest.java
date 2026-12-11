package be.kitchensync.auth.web.dto;

import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;

/** Body van {@code POST /auth/households/{id}/invitations} (API.md §3). */
public record CreateInvitationRequest(
        @NotBlank @Email String email,
        String note
) {
}
