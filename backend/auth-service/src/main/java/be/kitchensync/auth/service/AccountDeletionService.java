package be.kitchensync.auth.service;

import be.kitchensync.auth.domain.Household;
import be.kitchensync.auth.domain.HouseholdRole;
import be.kitchensync.auth.domain.Membership;
import be.kitchensync.auth.domain.User;
import be.kitchensync.auth.repository.EmailChangeTokenRepository;
import be.kitchensync.auth.repository.HouseholdRepository;
import be.kitchensync.auth.repository.MembershipRepository;
import be.kitchensync.auth.repository.PasswordResetTokenRepository;
import be.kitchensync.auth.repository.UserRepository;
import be.kitchensync.auth.web.ApiException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;

/**
 * Account-verwijdering (API.md §3, v0.1.20): {@code DELETE /auth/account}
 * voor de aanroeper zelf ({@code X-User-Id} uit de gateway — nooit de body).
 *
 * <p>Regels (vóórdat er iets wordt gewist gecheckt, zodat een 409 nooit
 * een half opgeruimde staat achterlaat):
 * <ul>
 *   <li><b>Eigenaar van huishoudens met andere leden → {@code 409 CONFLICT}:</b>
 *       eerst het eigenaarschap overdragen (same rule as
 *       {@code DELETE /auth/households/{id}/members/{userId}});
 *       {@code details.households} = de namen, zodat de app de juiste
 *       huishoudens kan benoemen.</li>
 *   <li><b>Eigenaar van huishoudens <i>zonder</i> andere leden</b> → dat
 *       huishouden wordt <b>ook</b> cascade-verwijderd — dezelfde cascade als
 *       {@code DELETE /auth/households/{id}} (zusterservices best-effort,
 *       dan auth-data), hergebruikt via {@link HouseholdService#deleteHousehold}.</li>
 *   <li>Alle overige lidmaatschappen (MEMBER in andermans huishoudens)
 *       worden beëindigd — de huishoudens zelf blijven bestaan.</li>
 *   <li><b>Alle</b> refresh-sessies van de user (elk huishouden + setup)
 *       worden ingetrokken — op elk apparaat is het account uitgelogd.</li>
 *   <li>Openstaande reset-/e-mailwijzigingsmachtigingen worden opgeruimd
 *       (na account-verwijdering onbruikbaar: de user bestaat niet meer).</li>
 *   <li>Het account zelf wordt verwijderd; allergenen en te-avoid-producten
 *       zijn element collections en verdwijnen mee (Hibernate cascade).</li>
 * </ul>
 *
 * <p>Avatar-/bestandsdata in file-service blijft tot GC (zelfde conventie als
 * {@code DELETE /auth/households/{id}}, API.md §3/§7).
 */
@Service
public class AccountDeletionService {

    private final UserRepository users;
    private final HouseholdRepository households;
    private final MembershipRepository memberships;
    private final RefreshSessionService refreshSessions;
    private final HouseholdService householdService;
    private final PasswordResetTokenRepository resetTokens;
    private final EmailChangeTokenRepository emailChangeTokens;

    public AccountDeletionService(UserRepository users,
                                  HouseholdRepository households,
                                  MembershipRepository memberships,
                                  RefreshSessionService refreshSessions,
                                  HouseholdService householdService,
                                  PasswordResetTokenRepository resetTokens,
                                  EmailChangeTokenRepository emailChangeTokens) {
        this.users = users;
        this.households = households;
        this.memberships = memberships;
        this.refreshSessions = refreshSessions;
        this.householdService = householdService;
        this.resetTokens = resetTokens;
        this.emailChangeTokens = emailChangeTokens;
    }

    @Transactional
    public void deleteAccount(String userId) {
        User user = users.findById(userId)
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Deze gebruiker bestaat niet (buiten jouw tenant)."));

        List<Membership> myMemberships = memberships.findByUserIdOrderByAddedAtAsc(userId);

        // 1. Blokkeer: eigenaarschap met nog andere leden → eerst overdragen.
        //    (Alle checks vóór de eerste wijziging: een 409 laat geen spoor na.)
        List<String> blockedHouseholds = new ArrayList<>();
        for (Membership m : myMemberships) {
            if (m.getRole() == HouseholdRole.OWNER
                    && memberships.countByHouseholdId(m.getHouseholdId()) > 1) {
                blockedHouseholds.add(householdName(m.getHouseholdId()));
            }
        }
        if (!blockedHouseholds.isEmpty()) {
            String names = String.join("\", \"", blockedHouseholds);
            throw new ApiException(409, "CONFLICT",
                    "Je bent nog eigenaar van \"" + names + "\". "
                            + "Draai eerst het eigenaarschap over, voordat je account kan worden verwijderd.",
                    Map.of("households", List.copyOf(blockedHouseholds)));
        }

        // 2. Alle refresh-sessies van de user intrekken (elk huishouden + setup).
        //    Volgorde-tipping: `deleteAllByUserId` draait in REQUIRES_NEW (eigen
        //    commit, zoals de reuse-detectie) — dus vóórdat de omvattende
        //    transactie zelf rijen in refresh_sessions lockt (de huishouden-
        //    cascade daaronder). Anders wacht de REQUIRES_NEW-transactie op de
        //    eigen transactie: self-deadlock. En ná de 409-check, zodat een
        //    geweigerde verwijdering niet toch uitlogt.
        refreshSessions.revokeAllForUser(userId);

        // 3. Huishoudens waarvan de user de enige lid is (dus OWNER) →
        //    cascade-verwijderen; de overige (MEMBER) blijven bestaan.
        for (Membership m : myMemberships) {
            if (m.getRole() == HouseholdRole.OWNER) {
                // deleteHousehold doet zelf de OWNER-check (de user is het)
                // en de volledige cascade (zusterservices + auth-data).
                householdService.deleteHousehold(m.getHouseholdId(), userId);
            }
        }

        // 4. Overige lidmaatschappen beëindigen.
        memberships.deleteByUserId(userId);

        // 5. Machtigingen van de user opruimen: na account-verwijdering
        //    onbruikbaar (de user bestaat niet meer) — geen dode rijen.
        resetTokens.deleteAllByUserId(userId);
        emailChangeTokens.deleteAllByUserId(userId);

        // 6. Het account zelf; de element collections (allergenen,
        //    te-avoid-producten) worden door Hibernate mee verwijderd.
        users.delete(user);
    }

    private String householdName(String householdId) {
        return households.findById(householdId).map(Household::getName)
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Huishouden niet gevonden."));
    }
}