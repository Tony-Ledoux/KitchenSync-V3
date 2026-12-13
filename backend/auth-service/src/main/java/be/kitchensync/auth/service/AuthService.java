package be.kitchensync.auth.service;

import be.kitchensync.auth.config.AuthJwtProperties;
import be.kitchensync.auth.domain.Household;
import be.kitchensync.auth.domain.HouseholdRole;
import be.kitchensync.auth.domain.Membership;
import be.kitchensync.auth.domain.User;
import be.kitchensync.auth.jwt.JwtService;
import be.kitchensync.auth.repository.HouseholdRepository;
import be.kitchensync.auth.repository.MembershipRepository;
import be.kitchensync.auth.repository.UserRepository;
import be.kitchensync.auth.web.ApiException;
import be.kitchensync.auth.web.dto.ChangePasswordRequest;
import be.kitchensync.auth.web.dto.CreateHouseholdRequest;
import be.kitchensync.auth.web.dto.HouseholdDto;
import be.kitchensync.auth.web.dto.LoginResponse;
import be.kitchensync.auth.web.dto.PatchMeRequest;
import be.kitchensync.auth.web.dto.RegisterRequest;
import be.kitchensync.auth.web.dto.SwitchRequest;
import be.kitchensync.auth.web.dto.TokenPairResponse;
import be.kitchensync.auth.web.dto.UserResponse;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.format.DateTimeParseException;
import java.util.List;
import java.util.UUID;

/**
 * Autorisatiedomein (API.md §3). Tenancy-regel: services zien alleen de
 * gateway-headers ({@code X-User-Id}/{@code X-Household-Id}) — de userId
 * komt hier dus als parameter, nooit uit de body.
 */
@Service
public class AuthService {

    private final UserRepository users;
    private final HouseholdRepository households;
    private final MembershipRepository memberships;
    private final JwtService jwt;
    private final RefreshSessionService refreshSessions;
    private final BCryptPasswordEncoder passwordEncoder = new BCryptPasswordEncoder();

    public AuthService(UserRepository users,
                       HouseholdRepository households,
                       MembershipRepository memberships,
                       JwtService jwt,
                       RefreshSessionService refreshSessions) {
        this.users = users;
        this.households = households;
        this.memberships = memberships;
        this.jwt = jwt;
        this.refreshSessions = refreshSessions;
    }

    // ── Publiek ────────────────────────────────────────────────────────

    @Transactional
    public UserResponse register(RegisterRequest req) {
        String email = normalizeEmail(req.email());
        if (users.existsByEmail(email)) {
            throw new ApiException(409, "CONFLICT", "Er is al een account met dit e-mailadres.");
        }
        User user = new User(UUID.randomUUID().toString(), email,
                passwordEncoder.encode(req.password()), null);
        users.save(user);
        return toUserResponse(user);
    }

    @Transactional
    /**
     * Login-flow (API.md §2.1/§3, v0.1.3):
     * <ul>
     *   <li>**Exact 1** huishouden → direct een huishoudensgebonden sessie
     *       (actief huishouden = dat lidmaatschap; wisselbaar via /auth/switch).</li>
     *   <li>**0 of 2+** huishoudens → **setup-sessie**: tokens zonder
     *       householdId/householdRole-claims. De app biedt dan aan om een
     *       huishouden aan te maken, een uitnodiging te accepteren, of bij
     *       meerdere huishoudens er één te kiezen (POST /auth/switch).</li>
     * </ul>
     */
    public LoginResponse login(String emailRaw, String password) {
        String email = normalizeEmail(emailRaw);
        User user = users.findByEmail(email)
                .orElseThrow(() -> new ApiException(401, "UNAUTHENTICATED",
                        "Onbekend e-mailadres of onjuist wachtwoord."));
        if (!passwordEncoder.matches(password, user.getPasswordHash())) {
            throw new ApiException(401, "UNAUTHENTICATED",
                    "Onbekend e-mailadres of onjuist wachtwoord.");
        }
        List<Membership> myMemberships = memberships.findByUserIdOrderByAddedAtAsc(user.getId());
        if (myMemberships.size() == 1) {
            return issueFor(user, myMemberships.get(0).getHouseholdId(), myMemberships);
        }
        return issueSetup(user, myMemberships);
    }

    /** Setup-sessie: tokens zonder huishouden; alle huishoudens zijn "niet actief". */
    private LoginResponse issueSetup(User user, List<Membership> myMemberships) {
        String accessToken = jwt.issueAccessToken(user.getId(), null, null);
        String refreshToken = refreshSessions.issue(user.getId(), null);
        List<HouseholdDto> householdDtos = myMemberships.stream()
                .map(m -> new HouseholdDto(
                        m.getHouseholdId(),
                        householdName(m.getHouseholdId()),
                        m.getRole().name(),
                        false))
                .toList();
        return new LoginResponse(accessToken, refreshToken, toUserResponse(user), householdDtos);
    }

    // ── Authenticated (X-User-Id / X-Household-Id uit de gateway) ─────

    @Transactional(readOnly = true)
    public UserResponse me(String userId) {
        return toUserResponse(findUser(userId));
    }

    /**
     * Profiel-wijziging (API.md §3, v0.1.13/v0.1.16): naam, avatarRef,
     * allergenen, te-avoid-producten, geboortedatum.
     * <b>E-mail wijzigen gaat hier níét meer via</b> — die
     * loopt uitsluitend door de verificatie-flow
     * ({@link EmailChangeService}: aanvraag → code/link → confirm),
     * want het nieuwe adres moet eerst bestaan-checken én verifieerd
     * worden voordat de login-identiteit verandert.
     */
    @Transactional
    public UserResponse patchMe(String userId, PatchMeRequest req) {
        User user = findUser(userId);

        if (req.name() != null) {
            user.setName(req.name().isBlank() ? null : req.name().trim());
        }
        if (req.avatarRef() != null) {
            user.setAvatarRef(req.avatarRef().isBlank() ? null : req.avatarRef());
        }
        if (req.allergens() != null) {
            user.setAllergens(normalizeIdList(req.allergens()));
        }
        // Te-avoid-producten (v0.1.16): null = ongewijzigd, [] = wissen.
        // De product-ids worden ondoorzichtig opgeslagen (zelfde conventie
        // als allergenen) — géén cross-service-validatie.
        if (req.avoidProducts() != null) {
            user.setAvoidProducts(normalizeIdList(req.avoidProducts()));
        }
        // Geboortedatum: null = ongewijzigd, leeg = wissen, anders ISO YYYY-MM-DD
        // (zelfde tri-state-conventie als name/avatarRef).
        if (req.birthDate() != null) {
            if (req.birthDate().isBlank()) {
                user.setBirthDate(null);
            } else {
                try {
                    user.setBirthDate(LocalDate.parse(req.birthDate().trim()));
                } catch (DateTimeParseException e) {
                    throw new ApiException(400, "VALIDATION_ERROR",
                            "Geboortedatum is ongeldig (verwacht formaat: YYYY-MM-DD).");
                }
            }
        }
        users.save(user);
        return toUserResponse(user);
    }

    @Transactional
    public void changePassword(String userId, ChangePasswordRequest req) {
        User user = findUser(userId);
        if (!passwordEncoder.matches(req.oldPassword(), user.getPasswordHash())) {
            throw new ApiException(401, "UNAUTHENTICATED", "Het oude wachtwoord is onjuist.");
        }
        // Zinloze wijziging blokkeren (API.md §3): nieuw = oud mag niet.
        if (req.newPassword().equals(req.oldPassword())) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "Het nieuwe wachtwoord is identiek aan het oude — kies een ander wachtwoord.");
        }
        user.changePasswordHash(passwordEncoder.encode(req.newPassword()));
        users.save(user);
    }

    /**
     * Huishoudenslijst (API.md §3, v0.1.3): kan **leeg** zijn in de setup-fase;
     * {@code currentHouseholdId} = {@code null} (setup-sessie) → alle {@code isCurrent=false}.
     */
    @Transactional(readOnly = true)
    public List<HouseholdDto> households(String userId, String currentHouseholdId) {
        List<Membership> myMemberships = memberships.findByUserIdOrderByAddedAtAsc(userId);
        return myMemberships.stream()
                .map(m -> new HouseholdDto(
                        m.getHouseholdId(),
                        householdName(m.getHouseholdId()),
                        m.getRole().name(),
                        m.getHouseholdId().equals(currentHouseholdId)))
                .toList();
    }

    /**
     * Huishouden aanmaken (API.md §3, v0.1.3): retour is een **login-payload**
     * met tokens voor het nieuwe huishouden — de app is na deze call klaar
     * (zelfde patroon als de uitnodigingsacceptatie; geen aparte switch nodig).
     */
    @Transactional
    public LoginResponse createHousehold(String userId, CreateHouseholdRequest req) {
        User user = findUser(userId);
        String name = req.name().trim();
        Household household = new Household(UUID.randomUUID().toString(), name);
        households.save(household);
        memberships.save(new Membership(household.getId(), userId, HouseholdRole.OWNER));
        List<Membership> myMemberships = memberships.findByUserIdOrderByAddedAtAsc(userId);
        return issueFor(user, household.getId(), myMemberships);
    }

    @Transactional
    public LoginResponse switchHousehold(String userId, SwitchRequest req) {
        User user = findUser(userId);
        Membership target = memberships.findByHouseholdIdAndUserId(req.householdId(), userId)
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Je bent geen lid van dit huishouden."));
        List<Membership> myMemberships = memberships.findByUserIdOrderByAddedAtAsc(userId);
        return issueFor(user, target.getHouseholdId(), myMemberships);
    }

    /**
     * Intern (alleen de gateway): roteert de refresh-sessie voor
     * (userId, householdId) en geeft een nieuw access token.
     * {@code householdId} = {@code null} → setup-sessie (API.md §2.1 v0.1.3):
     * geen lidmaatschap-check (er is geen) en het nieuwe token blijft een setup-token.
     */
    @Transactional
    public TokenPairResponse refresh(String userId, String householdId, String refreshToken) {
        HouseholdRole role = null;
        if (householdId != null) {
            // Tenant-check: de refresh-sessie mag alleen voor een actief lidmaatschap roteren.
            role = memberships.findByHouseholdIdAndUserId(householdId, userId)
                    .map(Membership::getRole)
                    .orElseThrow(() -> new ApiException(401, "UNAUTHENTICATED",
                            "De sessie is niet (meer) geldig — log opnieuw in."));
        }
        String newRefresh = refreshSessions.rotate(userId, householdId, refreshToken);
        String newAccess = jwt.issueAccessToken(userId, householdId, role);
        return new TokenPairResponse(newAccess, newRefresh);
    }

    /**
     * Logout: refresh-sessie van het actieve huishouden intrekken (API.md §3) —
     * of de setup-sessie als de user geen actief huishouden heeft.
     */
    @Transactional
    public void logout(String userId, String householdId) {
        findUser(userId);
        if (householdId == null) {
            refreshSessions.revokeSetup(userId);
        } else {
            refreshSessions.revoke(userId, householdId);
        }
    }

    // ── Helpers ────────────────────────────────────────────────────────

    /**
     * Login-payload (tokens + user + huishoudenslijst) voor een bestaand
     * lidmaatschap — gebruikt door {@code /auth/login}, {@code /auth/switch}
     * en de uitnodigingsacceptatie.
     */
    public LoginResponse issueForUser(User user, String householdId) {
        return issueFor(user, householdId, memberships.findByUserIdOrderByAddedAtAsc(user.getId()));
    }

    private LoginResponse issueFor(User user, String currentHouseholdId, List<Membership> myMemberships) {
        Membership current = myMemberships.stream()
                .filter(m -> m.getHouseholdId().equals(currentHouseholdId))
                .findFirst().orElseThrow();
        String accessToken = jwt.issueAccessToken(user.getId(), currentHouseholdId, current.getRole());
        String refreshToken = refreshSessions.issue(user.getId(), currentHouseholdId);
        List<HouseholdDto> householdDtos = myMemberships.stream()
                .map(m -> new HouseholdDto(
                        m.getHouseholdId(),
                        householdName(m.getHouseholdId()),
                        m.getRole().name(),
                        m.getHouseholdId().equals(currentHouseholdId)))
                .toList();
        return new LoginResponse(accessToken, refreshToken, toUserResponse(user), householdDtos);
    }

    private User findUser(String userId) {
        return users.findById(userId)
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Deze gebruiker bestaat niet (buiten jouw tenant)."));
    }

    private String householdName(String householdId) {
        return households.findById(householdId).map(Household::getName)
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND", "Huishouden niet gevonden."));
    }

    private static String normalizeEmail(String email) {
        return email.trim().toLowerCase(java.util.Locale.ROOT);
    }

    private static UserResponse toUserResponse(User user) {
        // List.copyOf: de lazy JPA-collectie **binnen** de transactie
        // kopiëren — anders serialiseert Jackson de PersistentList na
        // transactie-einde → LazyInitializationException.
        // normalizeIdList: oude `custom_text`-rijen (vóór v0.1.14)
        // hebben `allergen_id = NULL` — die null's lekken niet de API in.
        return new UserResponse(
                user.getId(),
                user.getEmail(),
                user.getName(),
                user.getAvatarRef(),
                List.copyOf(normalizeIdList(user.getAllergens())),
                List.copyOf(normalizeIdList(user.getAvoidProducts())),
                user.getBirthDate());
    }

    /**
     * Masterlist-/product-ids normaliseren (API.md §3 v0.1.14/v0.1.16):
     * alleen de (ge-trimmede, niet-lege) ids blijven staan — voor zowel
     * allergenen (EU-14-slugs) als te-avoid-producten (product-ids).
     */
    static List<String> normalizeIdList(List<String> ids) {
        if (ids == null) {
            return List.of();
        }
        return ids.stream()
                .filter(a -> a != null && !a.isBlank())
                .map(String::trim)
                .toList();
    }
}
