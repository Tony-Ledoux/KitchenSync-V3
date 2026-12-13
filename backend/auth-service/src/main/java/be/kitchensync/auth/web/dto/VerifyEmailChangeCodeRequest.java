package be.kitchensync.auth.web.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;

/**
 * {@code POST /auth/email-change/verify-code} (API.md §3, v0.1.13 —
 * publiek): de 6-cijferige code én het nieuwe e-mailadres samen vormen
 * de machtiging (zelfde binding-patroon als password-reset v0.1.8). De
 * code wordt alleen geaccepteerd als ze tot <b>dit</b> adres hoort; bij
 * een match mint de service een token voor {@code /auth/email-change/confirm}.
 */
public record VerifyEmailChangeCodeRequest(
        @NotBlank String newEmail,
        @NotBlank @Pattern(regexp = "^\\d{6}$") String code
) {
}
