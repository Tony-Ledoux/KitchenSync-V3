package be.kitchensync.auth.web;

import be.kitchensync.auth.service.EmailChangeService;
import be.kitchensync.auth.web.dto.ConfirmEmailChangeRequest;
import be.kitchensync.auth.web.dto.RequestEmailChangeRequest;
import be.kitchensync.auth.web.dto.VerifyEmailChangeCodeRequest;
import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RestController;

/**
 * E-mailadres wijzigen via verificatie (API.md §3, v0.1.13). De
 * aanvrage is auth'd (userId uit de gateway-header {@code X-User-Id});
 * de overige routes zijn <b>publiek</b> (gateway: unsecure) — de
 * machtiging is de deep-link-token, de gemitte code-token, of de code
 * + het nieuwe adres (samen):
 *
 * <ul>
 *   <li>{@code POST /auth/me/email-change} (auth'd) → {@code 202} +
 *       "verificatie-e-mail is gestuurd naar {newEmail}".
 *       Bestaat het nieuwe adres al → directe {@code 409 CONFLICT}
 *       (bewuste afwijking van de reset-flow's anti-lek); hetzelfde
 *       adres als nu → {@code 400}.</li>
 *   <li>{@code POST /auth/email-change/verify-code} (publiek) →
 *       {@code {newEmail, code}}; bij een match {@code 200} met de
 *       gemitte {@code token} (voor {@code /confirm}); 404 onbekende
 *       code of code die niet tot dit adres hoort · 410 verlopen ·
 *       409 al gebruikt · 400 onjuiste vorm.</li>
 *   <li>{@code POST /auth/email-change/confirm} (publiek) → {@code 204};
 *       machtiging = de token (deep-link óf de gemitte code-token);
 *       404/410/409 bij onbekend/verlopen/al-gebruikte token, 409 als
 *       het nieuwe adres intussen ingepakt is. Succes = e-mail gewijzigd,
 *       record gebruikt, <b>alle</b> refresh-sessies van de user
 *       ingetrokken (e-mail = login-identiteit).</li>
 *   <li>{@code GET /auth/email-change/{token}/status} (publiek) →
 *       read-only check: {@code 204} als de token geldig is;
 *       404/410/409 idem {@code /confirm} — de app toont de fout
 *       vóórdat de user bevestigt.</li>
 * </ul>
 */
@RestController
public class EmailChangeController {

    private final EmailChangeService service;

    public EmailChangeController(EmailChangeService service) {
        this.service = service;
    }

    /**
     * Auth'd aanvraag: {@code {newEmail}} + de userId uit de
     * gateway-header. Retour {@code 202} + de melding die de app toont
     * (verificatie-e-mail is gestuurd naar het nieuwe adres).
     */
    @PostMapping("/auth/me/email-change")
    public ResponseEntity<MessageResponse> request(
            @RequestHeader("X-User-Id") String userId,
            @Valid @RequestBody RequestEmailChangeRequest req) {
        EmailChangeService.CreatedChange change = service.request(userId, req.newEmail());
        return ResponseEntity.accepted().body(new MessageResponse(
                "Een verificatie-e-mail is gestuurd naar " + change.newEmail()
                        + ". Bevestig de wijziging met de link of de code in die e-mail."));
    }

    /**
     * Code-check met e-mailbinding: {@code {newEmail, code}}. De code
     * wordt geaccepteerd als ze geldig is <b>en</b> tot dit adres hoort;
     * dan mint de service een token dat de app gebruikt voor
     * {@code /confirm} (zelfde pad als de deep link). Foutcodes: 400
     * onjuiste vorm · 404 onbekende code óf code die niet tot dit adres
     * hoort · 410 verlopen · 409 al gebruikt.
     */
    @PostMapping("/auth/email-change/verify-code")
    public ResponseEntity<TokenResponse> verifyCode(
            @Valid @RequestBody VerifyEmailChangeCodeRequest req) {
        return ResponseEntity.ok(new TokenResponse(service.verifyCode(req.newEmail(), req.code())));
    }

    /**
     * Eénmalige bevestiging → e-mailadres gewijzigd; alle
     * refresh-sessies van de user ingetrokken (op elk apparaat opnieuw
     * inloggen). Machtiging = de token (deep-link óf de gemitte
     * code-token) — één record, éénmalig.
     */
    @PostMapping("/auth/email-change/confirm")
    public ResponseEntity<Void> confirm(@Valid @RequestBody ConfirmEmailChangeRequest req) {
        service.confirm(req.token());
        return ResponseEntity.noContent().build();
    }

    /**
     * Read-only statuscheck: {@code 204} als de token geldig is;
     * 404/410/409 (zelfde codes en messages als {@code /confirm})
     * anders. De token is de deep-link-token óf de gemitte code-token —
     * het verificatie-scherm gebruikt beide. De machtiging wordt niet
     * opgebruikt.
     */
    @GetMapping("/auth/email-change/{token}/status")
    public ResponseEntity<Void> status(@PathVariable String token) {
        service.status(token);
        return ResponseEntity.noContent().build();
    }

    public record MessageResponse(String message) {
    }

    public record TokenResponse(String token) {
    }
}
