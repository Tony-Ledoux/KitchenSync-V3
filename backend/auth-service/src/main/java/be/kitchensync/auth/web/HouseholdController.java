package be.kitchensync.auth.web;

import be.kitchensync.auth.domain.Invitation;
import be.kitchensync.auth.service.ChildProfileService;
import be.kitchensync.auth.service.HouseholdService;
import be.kitchensync.auth.service.InvitationService;
import be.kitchensync.auth.web.dto.ChildDto;
import be.kitchensync.auth.web.dto.CreateChildRequest;
import be.kitchensync.auth.web.dto.CreateInvitationRequest;
import be.kitchensync.auth.web.dto.InvitationDto;
import be.kitchensync.auth.web.dto.InvitationResponse;
import be.kitchensync.auth.web.dto.MembersResponse;
import be.kitchensync.auth.web.dto.PatchChildRequest;
import be.kitchensync.auth.web.dto.TransferOwnerRequest;
import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

/**
 * Huishouden-gerelateerde endpoints (API.md §3 "Huishouden & lidmaatschap" + "Kindprofielen").
 * Tenant-context komt uitsluitend uit de gateway-headers; de rollenplicht
 * beoordeelt de service zelf op het doel-huishouden uit de URL.
 */
@RestController
@RequestMapping("/auth/households/{householdId}")
public class HouseholdController {

    private final HouseholdService householdService;
    private final InvitationService invitationService;
    private final ChildProfileService childProfileService;

    public HouseholdController(HouseholdService householdService,
                               InvitationService invitationService,
                               ChildProfileService childProfileService) {
        this.householdService = householdService;
        this.invitationService = invitationService;
        this.childProfileService = childProfileService;
    }

    // ── Leden ──────────────────────────────────────────────────────────

    @GetMapping("/members")
    public MembersResponse members(@PathVariable String householdId,
                                   @RequestHeader("X-User-Id") String userId) {
        return householdService.members(householdId, userId);
    }

    @DeleteMapping("/members/{memberUserId}")
    public ResponseEntity<Void> removeMember(@PathVariable String householdId,
                                             @PathVariable String memberUserId,
                                             @RequestHeader("X-User-Id") String userId) {
        householdService.removeMember(householdId, userId, memberUserId);
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/transfer-owner")
    public ResponseEntity<Void> transferOwner(@PathVariable String householdId,
                                              @RequestHeader("X-User-Id") String userId,
                                              @Valid @RequestBody TransferOwnerRequest req) {
        householdService.transferOwner(householdId, userId, req.toUserId());
        return ResponseEntity.noContent().build();
    }

    /** (OWNER) Huishouden + al zijn data cascade verwijderen. */
    @DeleteMapping
    public ResponseEntity<Void> deleteHousehold(@PathVariable String householdId,
                                                @RequestHeader("X-User-Id") String userId) {
        householdService.deleteHousehold(householdId, userId);
        return ResponseEntity.noContent().build();
    }

    // ── Uitnodigingen ──────────────────────────────────────────────────

    @PostMapping("/invitations")
    public InvitationResponse createInvitation(@PathVariable String householdId,
                                               @RequestHeader("X-User-Id") String userId,
                                               @Valid @RequestBody CreateInvitationRequest req) {
        // De service retourneert de uitnodiging mét de plaintext-code (de
        // code hoort alleen in de e-mail — de API stuurt hem niet weg).
        InvitationService.CreatedInvitation created = invitationService.create(householdId, userId, req);
        Invitation invitation = created.invitation();
        return new InvitationResponse(invitation.getId(), invitation.getEmail(), invitation.getExpiresAt());
    }

    @GetMapping("/invitations")
    public List<InvitationDto> pendingInvitations(@PathVariable String householdId,
                                                  @RequestHeader("X-User-Id") String userId) {
        return invitationService.listPending(householdId, userId);
    }

    @DeleteMapping("/invitations/{invitationId}")
    public ResponseEntity<Void> revokeInvitation(@PathVariable String householdId,
                                                 @PathVariable String invitationId,
                                                 @RequestHeader("X-User-Id") String userId) {
        invitationService.revoke(householdId, userId, invitationId);
        return ResponseEntity.noContent().build();
    }

    // ── Kindprofielen ──────────────────────────────────────────────────

    @GetMapping("/children")
    public List<ChildDto> listChildren(@PathVariable String householdId,
                                       @RequestHeader("X-User-Id") String userId) {
        return childProfileService.list(householdId, userId);
    }

    @PostMapping("/children")
    public ChildDto createChild(@PathVariable String householdId,
                                @RequestHeader("X-User-Id") String userId,
                                @Valid @RequestBody CreateChildRequest req) {
        return childProfileService.create(householdId, userId, req);
    }

    @PatchMapping("/children/{childId}")
    public ChildDto patchChild(@PathVariable String householdId,
                               @PathVariable String childId,
                               @RequestHeader("X-User-Id") String userId,
                               @Valid @RequestBody PatchChildRequest req) {
        return childProfileService.patch(householdId, userId, childId, req);
    }

    @DeleteMapping("/children/{childId}")
    public ResponseEntity<Void> deleteChild(@PathVariable String householdId,
                                            @PathVariable String childId,
                                            @RequestHeader("X-User-Id") String userId) {
        childProfileService.delete(householdId, userId, childId);
        return ResponseEntity.noContent().build();
    }
}
