package be.kitchensync.auth.service;

import be.kitchensync.auth.domain.HouseholdRole;
import be.kitchensync.auth.domain.Membership;
import be.kitchensync.auth.repository.MembershipRepository;
import be.kitchensync.auth.web.ApiException;
import org.springframework.stereotype.Component;

/**
 * Tenancy-check voor {@code /auth/households/{id}/*}-endpoints (API.md §2.3):
 * de rolplicht komt van de URL (het doel-huishouden), niet van de
 * active-sessie-header — een user mag in huishouden A actief zijn en in
 * huishouden B een kindprofiel beheren.
 *
 * <ul>
 *   <li>Niet-lid van het doel-huishouden → <b>404</b> (anti-lek: buiten je tenant = 404).</li>
 *   <li>Lid maar onvoldoende rol → <b>403 FORBIDDEN</b>.</li>
 * </ul>
 */
@Component
public class TenancyGuard {

    private final MembershipRepository memberships;

    public TenancyGuard(MembershipRepository memberships) {
        this.memberships = memberships;
    }

    /** Lidmaatschap vereist (rol onbesproken); niet-lid → 404. */
    public Membership requireMember(String householdId, String userId) {
        return memberships.findByHouseholdIdAndUserId(householdId, userId)
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Je bent geen lid van dit huishouden."));
    }

    /** Eén van de meegegeven rollen vereist; niet-lid → 404, onvoldoende rol → 403. */
    public Membership requireRole(String householdId, String userId, HouseholdRole... allowed) {
        Membership membership = requireMember(householdId, userId);
        for (HouseholdRole role : allowed) {
            if (membership.getRole() == role) {
                return membership;
            }
        }
        throw new ApiException(403, "FORBIDDEN",
                "Voor deze handeling heb je een hogere rol in dit huishouden nodig.");
    }
}
