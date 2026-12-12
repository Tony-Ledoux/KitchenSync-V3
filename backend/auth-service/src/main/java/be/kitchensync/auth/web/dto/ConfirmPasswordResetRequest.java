package be.kitchensync.auth.web.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

/**
 * {@code POST /auth/password-reset/confirm} (API.md §3 — publiek).
 *
 * <p>De {@code token} is de link-token (deep link/QR) of de gemitte
 * code-token (API.md v0.1.8, na een geslaagde code-check) — beide worden
 * server-side op dezelfde manier gevalideerd.
 */
public record ConfirmPasswordResetRequest(
        @NotBlank String token,
        @NotBlank @Size(min = 8, max = 200) String newPassword
) {
}
