package be.kitchensync.auth.web.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

/** `POST /auth/password-reset/confirm` (API.md §3, v0.1.4 — publiek). */
public record ConfirmPasswordResetRequest(
        @NotBlank String token,
        @NotBlank @Size(min = 8, max = 200) String newPassword
) {
}
