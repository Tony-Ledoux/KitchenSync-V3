package be.kitchensync.auth.web.dto;

/**
 * Body van {@code POST /auth/invitations/accept} (API.md §3, v0.1.17):
 * exact één van de twee machtigingsvormen —
 * <ul>
 *   <li>{@code {token}} — de uitnodigingstoken uit de link/QR (bearer-vorm), óf</li>
 *   <li>{@code {code, email}} — de 6-cijferige code + het e-mailadres waar de
 *       uitnodiging naar is gestuurd (beide samen).</li>
 * </ul>
 * De acceptatie is <b>geauthenticeerd</b>: de aanroeper ({@code X-User-Id}
 * uit de gateway-header) wordt als MEMBER aan het uitgenodigde huishouden
 * toegevoegd — er wordt géén account aangemaakt.
 */
public record AcceptInvitationRequest(
        String token,
        String code,
        String email
) {

    /** Link/QR-pad: de token is de machtiging. */
    public boolean hasToken() {
        return token != null && !token.isBlank();
    }

    /** Code-pad: code + e-mailadres samen vormen de machtiging. */
    public boolean hasCodeAndEmail() {
        return code != null && !code.isBlank()
                && email != null && !email.isBlank();
    }
}
