package be.kitchensync.auth.web.dto;

import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;

/**
 * {@code POST /auth/me/email-change} (API.md §3, v0.1.13 — auth'd; de
 * userId komt uit de gateway-header {@code X-User-Id}, nooit uit de body).
 */
public record RequestEmailChangeRequest(
        @NotBlank @Email String newEmail
) {
}
