package be.kitchensync.auth.service;

import be.kitchensync.auth.domain.ChildProfile;
import be.kitchensync.auth.domain.HouseholdRole;
import be.kitchensync.auth.domain.Membership;
import be.kitchensync.auth.domain.User;
import be.kitchensync.auth.repository.ChildProfileRepository;
import be.kitchensync.auth.repository.HouseholdRepository;
import be.kitchensync.auth.repository.InvitationRepository;
import be.kitchensync.auth.repository.MembershipRepository;
import be.kitchensync.auth.repository.RefreshSessionRepository;
import be.kitchensync.auth.repository.UserRepository;
import be.kitchensync.auth.web.ApiException;
import be.kitchensync.auth.web.dto.ChildDto;
import be.kitchensync.auth.web.dto.MemberDto;
import be.kitchensync.auth.web.dto.MembersResponse;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.Comparator;
import java.util.List;

/**
 * Lidmaatschap & rollen binnen een huishouden (API.md §3 "Huishouden & lidmaatschap"):
 * ledenoverzicht, lid-verwijderen, atomaire owner-overdracht en huishouden cascade-verwijderen.
 * Rollen worden door de service zelf gecontroleerd (API.md §2.3) — de frontend mag
 * knoppen verbergen, de backend beslist.
 */
@Service
public class HouseholdService {

    private final MembershipRepository memberships;
    private final UserRepository users;
    private final HouseholdRepository households;
    private final ChildProfileRepository childProfiles;
    private final InvitationRepository invitations;
    private final RefreshSessionRepository refreshSessions;
    private final TenancyGuard tenancy;
    private final HouseholdCascadeClient cascade;

    public HouseholdService(MembershipRepository memberships,
                            UserRepository users,
                            HouseholdRepository households,
                            ChildProfileRepository childProfiles,
                            InvitationRepository invitations,
                            RefreshSessionRepository refreshSessions,
                            TenancyGuard tenancy,
                            HouseholdCascadeClient cascade) {
        this.memberships = memberships;
        this.users = users;
        this.households = households;
        this.childProfiles = childProfiles;
        this.invitations = invitations;
        this.refreshSessions = refreshSessions;
        this.tenancy = tenancy;
        this.cascade = cascade;
    }

    /** Leden (OWNER eerst, daarna oud→nieuw) + kindprofielen van het huishouden. */
    @Transactional(readOnly = true)
    public MembersResponse members(String householdId, String callerId) {
        tenancy.requireMember(householdId, callerId);
        List<MemberDto> members = memberships.findByHouseholdId(householdId).stream()
                .sorted(Comparator
                        .comparing((Membership m) -> m.getRole() == HouseholdRole.OWNER ? 0 : 1)
                        .thenComparing(Membership::getAddedAt))
                .map(m -> toMemberDto(m))
                .toList();
        List<ChildDto> children = childProfiles.findByHouseholdIdOrderByCreatedAtAsc(householdId)
                .stream().map(this::toChildDto).toList();
        return new MembersResponse(members, children);
    }

    /**
     * Lid verwijderen (API.md §3):
     * <ul>
     *   <li>(OWNER) of <b>zelf</b> = uitloggen — elke lid mag zichzelf verwijderen;</li>
     *   <li>eigenaar verwijderen kan niet — eerst transfer-owner ({@code 409 CONFLICT});</li>
     *   <li>onbekend doel of buiten huishouden → 404 (anti-lek).</li>
     * </ul>
     */
    @Transactional
    public void removeMember(String householdId, String callerId, String targetUserId) {
        Membership caller = tenancy.requireMember(householdId, callerId);
        Membership target = memberships.findByHouseholdIdAndUserId(householdId, targetUserId)
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Deze gebruiker is geen lid van dit huishouden."));

        boolean selfRemoval = caller.getUserId().equals(target.getUserId());
        if (!selfRemoval && caller.getRole() != HouseholdRole.OWNER) {
            throw new ApiException(403, "FORBIDDEN",
                    "Alleen de eigenaar kan andere leden verwijderen.");
        }
        if (target.getRole() == HouseholdRole.OWNER) {
            throw new ApiException(409, "CONFLICT",
                    "De eigenaar kan niet worden verwijderd — draai eerst de eigendom over (transfer-owner).");
        }

        // Sessies van het verwijderde lid voor dit huishouden direct kwijt.
        refreshSessions.deleteByUserIdAndHouseholdId(target.getUserId(), householdId);
        memberships.delete(target);
    }

    /**
     * Atomaire owner-overdracht (API.md §3): beide rolwijzigingen in één
     * transactie — er is nooit een moment zonder OWNER. Doel geen lid → 409.
     */
    @Transactional
    public void transferOwner(String householdId, String callerId, String toUserId) {
        Membership caller = tenancy.requireRole(householdId, callerId, HouseholdRole.OWNER);
        Membership target = memberships.findByHouseholdIdAndUserId(householdId, toUserId)
                .orElseThrow(() -> new ApiException(409, "CONFLICT",
                        "De doelgebruiker is geen lid van dit huishouden."));

        target.setRole(HouseholdRole.OWNER);
        if (!caller.getUserId().equals(target.getUserId())) {
            caller.setRole(HouseholdRole.MEMBER);
        }
        memberships.save(caller);
        memberships.save(target);
    }

    /**
     * Huishouden + al zijn data verwijderen (API.md §3, OWNER). Eerst de
     * zusterservices (best-effort, zie {@link HouseholdCascadeClient}),
     * daarna de auth-data: kindprofielen, uitnodigingen, sessies, lidmaatschappen.
     */
    @Transactional
    public void deleteHousehold(String householdId, String callerId) {
        tenancy.requireRole(householdId, callerId, HouseholdRole.OWNER);
        cascade.notifyHouseholdDeleted(householdId, callerId);
        childProfiles.deleteByHouseholdId(householdId);
        invitations.deleteByHouseholdId(householdId);
        refreshSessions.deleteByHouseholdId(householdId);
        memberships.deleteByHouseholdId(householdId);
        households.deleteById(householdId);
    }

    // ── Mapping ────────────────────────────────────────────────────────

    private MemberDto toMemberDto(Membership membership) {
        User user = users.findById(membership.getUserId())
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Lid van dit huishouden bestaat niet meer."));
        return new MemberDto(
                user.getId(),
                user.getEmail(),
                user.getName(),
                membership.getRole().name(),
                // Lazy-collectie binnen de transactie kopiëren (anders
                // LazyInitializationException bij de JSON-serialisatie);
                // normalizeIdList: oude NULL-`allergen_id`-rijen (vóór
                // v0.1.14) lekken géén null de API in.
                List.copyOf(AuthService.normalizeIdList(user.getAllergens())),
                List.copyOf(AuthService.normalizeIdList(user.getAvoidProducts())),
                user.getBirthDate(),
                membership.getAddedAt());
    }

    private ChildDto toChildDto(ChildProfile child) {
        return new ChildDto(
                child.getId(),
                child.getName(),
                child.getBirthDate(),
                List.copyOf(AuthService.normalizeIdList(child.getAllergens())),
                List.copyOf(AuthService.normalizeIdList(child.getAvoidProducts())),
                child.getScheduleRef());
    }
}
