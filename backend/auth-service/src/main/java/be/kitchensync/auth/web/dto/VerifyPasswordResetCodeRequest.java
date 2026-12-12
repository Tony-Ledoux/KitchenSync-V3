package be.kitchensync.auth.web.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;

/**
 * {@code POST /auth/password-reset/verify-code} (API.md §3, v0.1.8 —
 * publiek): de 6-cijferige code én het e-mailadres samen vormen de
 * machtiging. De code wordt alleen geaccepteerd als ze tot <b>dit</b>
 * e-mailadres hoort; bij een match mint de service een token voor
 * {@code /confirm}.
 */
public record VerifyPasswordResetCodeRequest(
        @NotBlank String email,
        @NotBlank @Pattern(regexp = "^\\d{6}$") String code
) {
}
