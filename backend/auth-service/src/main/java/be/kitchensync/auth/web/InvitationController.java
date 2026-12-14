package be.kitchensync.auth.web;

import be.kitchensync.auth.service.InvitationService;
import be.kitchensync.auth.web.dto.AcceptInvitationRequest;
import be.kitchensync.auth.web.dto.LoginResponse;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * Uitnodigingsacceptatie (API.md §3 "Uitnodigingsacceptatie", v0.1.17).
 *
 * <p>Geauthenticeerd (gateway: géén unsecure route): de aanroeper komt uit
 * de gateway-header {@code X-User-Id} en wordt als MEMBER aan het
 * uitgenodigde huishouden toegevoegd — de backend maakt nooit een account
 * aan. Machtiging: {@code {token}} (link/QR) óf {@code {code, email}}.
 */
@RestController
@RequestMapping("/auth/invitations")
public class InvitationController {

    private final InvitationService invitationService;

    public InvitationController(InvitationService invitationService) {
        this.invitationService = invitationService;
    }

    @PostMapping("/accept")
    public LoginResponse accept(@RequestHeader("X-User-Id") String userId,
                                @RequestBody AcceptInvitationRequest req) {
        return invitationService.accept(userId, req);
    }
}
