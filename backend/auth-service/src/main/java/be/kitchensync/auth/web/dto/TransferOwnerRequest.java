package be.kitchensync.auth.web.dto;

import jakarta.validation.constraints.NotBlank;

/** Body van {@code POST /auth/households/{id}/transfer-owner} (API.md §3). */
public record TransferOwnerRequest(
        @NotBlank String toUserId
) {
}
