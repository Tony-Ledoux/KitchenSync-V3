package be.kitchensync.auth.web.dto;

import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;

/** `POST /auth/password-reset/request` (API.md §3, v0.1.4 — publiek). */
public record RequestPasswordResetRequest(
        @NotBlank @Email String email
) {
}
