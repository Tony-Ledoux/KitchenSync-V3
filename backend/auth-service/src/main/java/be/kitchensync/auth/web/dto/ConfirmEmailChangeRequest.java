package be.kitchensync.auth.web.dto;

import jakarta.validation.constraints.NotBlank;

/**
 * {@code POST /auth/email-change/confirm} (API.md §3, v0.1.13 — publiek).
 *
 * <p>De {@code token} is de deep-link-token ({@code /verify-email/{token}})
 * óf de gemitte code-token (retour van {@code verify-code}) — beide worden
 * server-side op dezelfde manier gevalideerd.
 */
public record ConfirmEmailChangeRequest(
        @NotBlank String token
) {
}
