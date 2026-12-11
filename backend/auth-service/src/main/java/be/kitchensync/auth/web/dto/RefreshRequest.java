package be.kitchensync.auth.web.dto;

import jakarta.validation.constraints.NotBlank;

/**
 * `POST /auth/refresh` — intern (alleen de gateway roept dit aan).
 * De gateway stuurt de claims van het **verlopen maar geldig-gehandte**
 * access token (sub → userId, householdId) plus de refresh-header.
 */
public record RefreshRequest(
        @NotBlank String userId,
        /** {@code null} = setup-sessie (user zonder actief huishouden; API.md §2.1). */
        String householdId,
        @NotBlank String refreshToken
) {
}
