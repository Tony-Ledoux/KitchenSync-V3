package be.kitchensync.mail.web;

import be.kitchensync.mail.service.MailRelayService;
import be.kitchensync.mail.web.dto.SendMailRequest;
import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * E-mail-relay (API.md §9). <b>Alleen intern</b> bereikbaar
 * (kitchensync-internal netwerk; de gateway routeert {@code /mail} niet):
 * de callende services (nu: auth-service) sturen afgemaakte inhoud aan.
 */
@RestController
@RequestMapping("/mail")
public class MailController {

    private final MailRelayService relay;

    public MailController(MailRelayService relay) {
        this.relay = relay;
    }

    /**
     * Synchroon versturen: {@code 200} = geaccepteerd door de SMTP-server;
     * {@code 400 VALIDATION_ERROR} = veldfout; {@code 502 SMTP_ERROR} =
     * versturen mislukt (de caller beslist of dat het request faalt).
     */
    @PostMapping("/send")
    public ResponseEntity<Void> send(@Valid @RequestBody SendMailRequest request) {
        relay.send(request);
        return ResponseEntity.ok().build();
    }
}
