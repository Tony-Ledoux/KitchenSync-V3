package be.kitchensync.auth.web;

import be.kitchensync.auth.service.PasswordResetService;
import be.kitchensync.auth.web.dto.ConfirmPasswordResetRequest;
import be.kitchensync.auth.web.dto.RequestPasswordResetRequest;
import be.kitchensync.auth.web.dto.VerifyPasswordResetCodeRequest;
import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * Wachtwoord vergeten (API.md §3, v0.1.4 + v0.1.8) — **publieke** routes
 * (gateway: unsecure). De machtiging is de link-token, de gemitte
 * code-token, of de code + e-mailadres (samen):
 *
 * <ul>
 *   <li>{@code POST /request} → altijd dezelfde {@code 202} + message
 *       (anti-lek: onthult niet of het adres bestaat).</li>
 *   <li>{@code GET /{token}/status} (v0.1.5) → read-only check: {@code 204}
 *       als de token geldig is; 404/410/409 bij onbekend/verlopen/
 *       al-gebruikte token — de app toont de fout vóór invoer van het
 *       nieuwe wachtwoord. De token is de link-token óf de gemitte
 *       code-token (zelfde regels als {@code /confirm}).</li>
 *   <li>{@code POST /verify-code} (v0.1.8) → {@code {email, code}}: de code
 *       én het e-mailadres samen vormen de machtiging. Bij een match
 *       {@code 200} met de gemitte {@code token} (voor {@code /confirm});
 *       404 onbekende code of code die niet tot dit adres hoort ·
 *       410 verlopen · 409 al gebruikt · 400 onjuiste vorm.</li>
 *   <li>{@code POST /confirm} → {@code 204}; machtiging = de token (link/QR
 *       óf de gemitte code-token); 404/410/409 bij onbekend/verlopen/
 *       al-gebruikte token.</li>
 * </ul>
 */
@RestController
@RequestMapping("/auth/password-reset")
public class PasswordResetController {

    private final PasswordResetService service;

    public PasswordResetController(PasswordResetService service) {
        this.service = service;
    }

    /** Altijd hetzelfde antwoord — de server onthult nooit of het adres bestaat. */
    @PostMapping("/request")
    public ResponseEntity<MessageResponse> request(@Valid @RequestBody RequestPasswordResetRequest req) {
        service.request(req.email());
        return ResponseEntity.accepted()
                .body(new MessageResponse(PasswordResetService.REQUEST_MESSAGE));
    }

    /**
     * Read-only statuscheck (API.md v0.1.5): {@code 204} als de token geldig
     * is; 404/410/409 (zelfde codes en messages als {@code /confirm})
     * anders. De token is de link-token (deep link/QR) óf de gemitte
     * code-token (v0.1.8) — het reset-scherm gebruikt beide. De machtiging
     * wordt niet opgebruikt.
     */
    @GetMapping("/{token}/status")
    public ResponseEntity<Void> status(@PathVariable String token) {
        service.status(token);
        return ResponseEntity.noContent().build();
    }

    /**
     * Code-check met e-mailbinding (API.md v0.1.8): {@code {email, code}}.
     * De code wordt geaccepteerd als ze geldig is <b>en</b> tot dit
     * e-mailadres hoort; dan mint de service een token dat de app gebruikt
     * voor {@code /confirm} (zelfde pad als de link/QR). Foutcodes: 400
     * onjuiste vorm · 404 onbekende code óf code die niet tot dit adres
     * hoort · 410 verlopen · 409 al gebruikt.
     */
    @PostMapping("/verify-code")
    public ResponseEntity<TokenResponse> verifyCode(@Valid @RequestBody VerifyPasswordResetCodeRequest req) {
        return ResponseEntity.ok(new TokenResponse(service.verifyCode(req.email(), req.code())));
    }

    /**
     * Eénmalige bevestiging → nieuw wachtwoord; alle sessies van de user
     * ingetrokken. Machtiging = de token (link/QR óf de gemitte code-token,
     * v0.1.8) — één record, éénmalig.
     */
    @PostMapping("/confirm")
    public ResponseEntity<Void> confirm(@Valid @RequestBody ConfirmPasswordResetRequest req) {
        service.confirm(req.token(), req.newPassword());
        return ResponseEntity.noContent().build();
    }

    public record MessageResponse(String message) {
    }

    public record TokenResponse(String token) {
    }
}
