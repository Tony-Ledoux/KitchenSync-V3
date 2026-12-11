package be.kitchensync.auth.web;

import be.kitchensync.auth.service.InvitationService;
import be.kitchensync.auth.web.dto.AcceptInvitationRequest;
import be.kitchensync.auth.web.dto.LoginResponse;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * Publieke uitnodigingsacceptatie (API.md §3 "Uitnodigingsacceptatie") —
 * geen token: de uitnodiging zelf is de machtiging (gateway: unsecure route).
 */
@RestController
@RequestMapping("/auth/invitations")
public class InvitationController {

    private final InvitationService invitationService;

    public InvitationController(InvitationService invitationService) {
        this.invitationService = invitationService;
    }

    @PostMapping("/accept")
    public LoginResponse accept(@Valid @RequestBody AcceptInvitationRequest req) {
        return invitationService.accept(req);
    }
}
