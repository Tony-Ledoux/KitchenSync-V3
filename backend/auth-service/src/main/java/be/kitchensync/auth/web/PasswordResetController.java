package be.kitchensync.auth.web;

import be.kitchensync.auth.service.PasswordResetService;
import be.kitchensync.auth.web.dto.ConfirmPasswordResetRequest;
import be.kitchensync.auth.web.dto.RequestPasswordResetRequest;
import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * Wachtwoord vergeten (API.md §3, v0.1.4) — twee **publieke** routes
 * (gateway: unsecure), de token is de machtiging:
 *
 * <ul>
 *   <li>{@code POST /request} → altijd dezelfde {@code 202} + message
 *       (anti-lek: onthult niet of het adres bestaat).</li>
 *   <li>{@code GET /{token}/status} (v0.1.5) → read-only check: {@code 204}
 *       als de link geldig is; 404/410/409 bij onbekend/verlopen/
 *       al-gebruikte link — de app toont de fout vóór invoer van het
 *       nieuwe wachtwoord.</li>
 *   <li>{@code POST /confirm} → {@code 204}; 404/410/409 bij
 *       onbekend/verlopen/al-gebruikte link.</li>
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
     * Read-only statuscheck (API.md v0.1.5): {@code 204} als de link geldig
     * is; 404/410/409 (zelfde codes en messages als {@code /confirm})
     * anders. De link wordt niet opgebruikt.
     */
    @GetMapping("/{token}/status")
    public ResponseEntity<Void> status(@PathVariable String token) {
        service.status(token);
        return ResponseEntity.noContent().build();
    }

    /** Eénmalige link → nieuw wachtwoord; alle sessies van de user ingetrokken. */
    @PostMapping("/confirm")
    public ResponseEntity<Void> confirm(@Valid @RequestBody ConfirmPasswordResetRequest req) {
        service.confirm(req.token(), req.newPassword());
        return ResponseEntity.noContent().build();
    }

    public record MessageResponse(String message) {
    }
}
