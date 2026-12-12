package be.kitchensync.auth.web;

import be.kitchensync.auth.service.PasswordResetService;
import be.kitchensync.auth.web.dto.ConfirmPasswordResetRequest;
import be.kitchensync.auth.web.dto.RequestPasswordResetRequest;
import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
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

    /** Eénmalige link → nieuw wachtwoord; alle sessies van de user ingetrokken. */
    @PostMapping("/confirm")
    public ResponseEntity<Void> confirm(@Valid @RequestBody ConfirmPasswordResetRequest req) {
        service.confirm(req.token(), req.newPassword());
        return ResponseEntity.noContent().build();
    }

    public record MessageResponse(String message) {
    }
}
