package be.kitchensync.auth.service;

import be.kitchensync.auth.config.InvitationProperties;
import be.kitchensync.auth.domain.HouseholdRole;
import be.kitchensync.auth.domain.Invitation;
import be.kitchensync.auth.domain.InvitationStatus;
import be.kitchensync.auth.domain.Membership;
import be.kitchensync.auth.domain.User;
import be.kitchensync.auth.repository.InvitationRepository;
import be.kitchensync.auth.repository.MembershipRepository;
import be.kitchensync.auth.repository.UserRepository;
import be.kitchensync.auth.service.AuthService;
import be.kitchensync.auth.web.ApiException;
import be.kitchensync.auth.web.dto.AcceptInvitationRequest;
import be.kitchensync.auth.web.dto.CreateInvitationRequest;
import be.kitchensync.auth.web.dto.InvitationDto;
import be.kitchensync.auth.web.dto.InvitationResponse;
import be.kitchensync.auth.web.dto.LoginResponse;
import jakarta.mail.internet.MimeMessage;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.mail.javamail.JavaMailSender;
import org.springframework.mail.javamail.MimeMessageHelper;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.security.SecureRandom;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.Base64;
import java.util.List;
import java.util.Locale;
import java.util.UUID;

/**
 * Uitnodigingen (API.md §3): aanmaken (± e-mail via Mailpit), lijst, intrekken
 * en de "nooit dupliceren"-acceptatie. De e-mail van de uitnodiging is de
 * identiteit die wordt gekoppeld — een user kan zich dus niet via iemands link
 * bij een huishouden knopen met een ander account.
 */
@Service
public class InvitationService {

    private static final Logger log = LoggerFactory.getLogger(InvitationService.class);

    private final InvitationRepository invitations;
    private final UserRepository users;
    private final MembershipRepository memberships;
    private final TenancyGuard tenancy;
    private final InvitationProperties invitationProperties;
    private final JavaMailSender mailSender;
    private final AuthService authService;
    private final BCryptPasswordEncoder passwordEncoder = new BCryptPasswordEncoder();
    private final SecureRandom random = new SecureRandom();

    public InvitationService(InvitationRepository invitations,
                             UserRepository users,
                             MembershipRepository memberships,
                             TenancyGuard tenancy,
                             InvitationProperties invitationProperties,
                             JavaMailSender mailSender,
                             AuthService authService) {
        this.invitations = invitations;
        this.users = users;
        this.memberships = memberships;
        this.tenancy = tenancy;
        this.invitationProperties = invitationProperties;
        this.mailSender = mailSender;
        this.authService = authService;
    }

    /** Nieuwe uitnodiging (elke lid mag uitnodigen) + e-mail (best-effort). */
    @Transactional
    public InvitationResponse create(String householdId, String callerId, CreateInvitationRequest req) {
        tenancy.requireMember(householdId, callerId);
        String email = normalizeEmail(req.email());

        users.findByEmail(email)
                .flatMap(u -> memberships.findByHouseholdIdAndUserId(householdId, u.getId()))
                .ifPresent(m -> {
                    throw new ApiException(409, "CONFLICT",
                            "Deze persoon is al lid van dit huishouden.");
                });

        Invitation invitation = new Invitation(
                UUID.randomUUID().toString(),
                householdId,
                email,
                req.note() == null || req.note().isBlank() ? null : req.note().trim(),
                newToken(),
                callerId,
                Instant.now().plus(invitationProperties.ttl()));
        invitations.save(invitation);
        sendEmailBestEffort(invitation);
        return new InvitationResponse(invitation.getId(), invitation.getEmail(), invitation.getExpiresAt());
    }

    /** Openstaande (PENDING, nog niet verlopen) uitnodigingen, nieuwste eerst. */
    @Transactional(readOnly = true)
    public List<InvitationDto> listPending(String householdId, String callerId) {
        tenancy.requireMember(householdId, callerId);
        Instant now = Instant.now();
        return invitations.findByHouseholdIdAndStatusOrderByCreatedAtDesc(householdId, InvitationStatus.PENDING)
                .stream()
                .filter(inv -> inv.getExpiresAt().isAfter(now))
                .map(inv -> new InvitationDto(
                        inv.getId(), inv.getEmail(), inv.getNote(),
                        inv.getCreatedAt(), inv.getExpiresAt()))
                .toList();
    }

    /** Intrekken van een openstaande uitnodiging; al gebruikt → 409. */
    @Transactional
    public void revoke(String householdId, String callerId, String invitationId) {
        tenancy.requireMember(householdId, callerId);
        Invitation invitation = invitations.findById(invitationId)
                .filter(inv -> inv.getHouseholdId().equals(householdId))
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Deze uitnodiging bestaat niet (meer)."));
        if (invitation.getStatus() == InvitationStatus.ACCEPTED) {
            throw new ApiException(409, "CONFLICT", "Deze uitnodiging is al gebruikt.");
        }
        invitation.markRevoked();
        invitations.save(invitation);
    }

    /**
     * Acceptatie (API.md §3, de "nooit dupliceren"-regel):
     * <ol>
     *   <li>Onbekend/introkken → 404, verlopen → 410, al gebruikt → 409.</li>
     *   <li>E-mail heeft al een account → {@code password} mag niet meekomen (400);
     *       alleen het lidmaatschap wordt gekoppeld.</li>
     *   <li>Geen account → {@code password} verplicht (400); user + lidmaatschap
     *       in één transactie.</li>
     *   <li>Al lid → 409.</li>
     * </ol>
     * Retour: login-payload (tokens + user + huishoudens), zodat de app direct
     * kan doorgaan — zelfde vorm als {@code POST /auth/login}.
     */
    @Transactional
    public LoginResponse accept(AcceptInvitationRequest req) {
        Invitation invitation = invitations.findByToken(req.invitationToken())
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Onbekende uitnodiging."));
        if (invitation.getStatus() == InvitationStatus.REVOKED) {
            throw new ApiException(404, "RESOURCE_NOT_FOUND", "Onbekende uitnodiging.");
        }
        if (invitation.getStatus() == InvitationStatus.ACCEPTED) {
            throw new ApiException(409, "CONFLICT", "Deze uitnodiging is al gebruikt.");
        }
        if (invitation.getExpiresAt().isBefore(Instant.now())) {
            throw new ApiException(410, "GONE", "Deze uitnodiging is verlopen.");
        }

        String householdId = invitation.getHouseholdId();
        String email = invitation.getEmail();
        User user = users.findByEmail(email).orElse(null);

        if (user != null) {
            if (req.password() != null && !req.password().isBlank()) {
                throw new ApiException(400, "VALIDATION_ERROR",
                        "Dit e-mailadres heeft al een account — stuur geen wachtwoord mee.");
            }
            linkMembership(householdId, user, invitation);
        } else {
            if (req.password() == null || req.password().isBlank()) {
                throw new ApiException(400, "VALIDATION_ERROR",
                        "Stuur een wachtwoord mee voor het nieuwe account.");
            }
            user = new User(UUID.randomUUID().toString(), email,
                    passwordEncoder.encode(req.password()), null);
            users.save(user);
            linkMembership(householdId, user, invitation);
        }
        return authService.issueForUser(user, householdId);
    }

    // ── Helpers ────────────────────────────────────────────────────────

    private void linkMembership(String householdId, User user, Invitation invitation) {
        memberships.findByHouseholdIdAndUserId(householdId, user.getId())
                .ifPresent(m -> {
                    throw new ApiException(409, "CONFLICT",
                            "Je bent al lid van dit huishouden.");
                });
        memberships.save(new Membership(householdId, user.getId(), HouseholdRole.MEMBER));
        invitation.markAccepted(Instant.now());
        invitations.save(invitation);
    }

    /**
     * E-mail via de SMTP-server (dev: Mailpit). Best-effort: de uitnodiging is
     * al vastgelegd — een SMTP-storing mag de aanmaak niet laten mislukken.
     */
    private void sendEmailBestEffort(Invitation invitation) {
        String link = invitationProperties.baseUrl() + "/invite/" + invitation.getToken();
        DateTimeFormatter when = DateTimeFormatter.ISO_LOCAL_DATE_TIME
                .withZone(ZoneOffset.systemDefault());
        String body = "Je bent uitgenodigd om samen te koken in dit huishouden.\n\n"
                + "Accepteer je uitnodiging hier (geldig tot "
                + when.format(invitation.getExpiresAt()) + "):\n"
                + link + "\n\n"
                + (invitation.getNote() == null
                        ? "" : "Persoonlijke notitie: " + invitation.getNote() + "\n\n")
                + "— KitchenSync";
        try {
            MimeMessage message = mailSender.createMimeMessage();
            MimeMessageHelper helper = new MimeMessageHelper(message, false, "UTF-8");
            helper.setTo(invitation.getEmail());
            helper.setSubject("Uitnodiging — KitchenSync");
            helper.setText(body, false);
            mailSender.send(message);
        } catch (Exception e) {
            log.warn("Uitnodigings-e-mail naar {} kon niet verzonden worden (SMTP): {}",
                    invitation.getEmail(), e.getMessage());
        }
    }

    /** Nieuwe uitnodigingstoken: 256 bit, base64url (URL- en JSON-veilig). */
    private String newToken() {
        byte[] bytes = new byte[32];
        random.nextBytes(bytes);
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }

    private static String normalizeEmail(String email) {
        return email.trim().toLowerCase(Locale.ROOT);
    }
}
