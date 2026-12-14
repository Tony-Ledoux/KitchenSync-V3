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
import be.kitchensync.auth.util.QrPng;
import be.kitchensync.auth.web.ApiException;
import be.kitchensync.auth.web.dto.AcceptInvitationRequest;
import be.kitchensync.auth.web.dto.CreateInvitationRequest;
import be.kitchensync.auth.web.dto.InvitationDto;
import be.kitchensync.auth.web.dto.LoginResponse;
import be.kitchensync.auth.web.dto.MailSendRequest;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.io.IOException;
import java.io.InputStream;
import java.security.SecureRandom;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.Base64;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.UUID;

/**
 * Uitnodigingen (API.md §3): aanmaken (± e-mail via de mail-service), lijst,
 * intrekken en acceptatie (v0.1.17, zelfde machtigingsvorm als de
 * wachtwoord-reset v0.1.8):
 *
 * <ul>
 *   <li>De uitnodigings-e-mail bevat de link {@code {BASE_URL}/invite/{token}}
 *       (deep link/QR) én een <b>6-cijferige code</b> — in de DB alleen de
 *       SHA-256-hashes (zelfde principe als {@code PasswordResetToken}).</li>
 *   <li>Acceptatie is <b>geauthenticeerd</b>: de aanroeper ({@code X-User-Id}
 *       uit de gateway-header) wordt als MEMBER aan het huishouden van de
 *       uitnodiging toegevoegd. De backend maakt <b>nooit</b> een account
 *       aan — de app is vóór acceptatie altijd ingelogd (deep link: eerst
 *       inloggen, daarna de link volgen).</li>
 * </ul>
 */
@Service
public class InvitationService {

    private static final Logger log = LoggerFactory.getLogger(InvitationService.class);

    /** Logo voor de e-mailkop (inline, cid:logo in de template). */
    private static final String LOGO_RESOURCE = "static/images/logo.png";

    private final InvitationRepository invitations;
    private final UserRepository users;
    private final MembershipRepository memberships;
    private final TenancyGuard tenancy;
    private final InvitationProperties invitationProperties;
    private final MailClient mailClient;
    private final AuthService authService;
    private final SecureRandom random = new SecureRandom();

    public InvitationService(InvitationRepository invitations,
                             UserRepository users,
                             MembershipRepository memberships,
                             TenancyGuard tenancy,
                             InvitationProperties invitationProperties,
                             MailClient mailClient,
                             AuthService authService) {
        this.invitations = invitations;
        this.users = users;
        this.memberships = memberships;
        this.tenancy = tenancy;
        this.invitationProperties = invitationProperties;
        this.mailClient = mailClient;
        this.authService = authService;
    }

    /**
     * Nieuwe uitnodiging (elke lid mag uitnodigen) + e-mail (best-effort).
     * Retourneert de uitnodiging mét de plaintext-code — de code hoort
     * alleen in de e-mail (de API stuurt hem niet weg); integratietests
     * lezen ze vandaar (zelfde patroon als de reset-flow).
     */
    @Transactional
    public CreatedInvitation create(String householdId, String callerId, CreateInvitationRequest req) {
        tenancy.requireMember(householdId, callerId);
        String email = normalizeEmail(req.email());

        users.findByEmail(email)
                .flatMap(u -> memberships.findByHouseholdIdAndUserId(householdId, u.getId()))
                .ifPresent(m -> {
                    throw new ApiException(409, "CONFLICT",
                            "Deze persoon is al lid van dit huishouden.");
                });

        String code = newCode();
        Invitation invitation = new Invitation(
                UUID.randomUUID().toString(),
                householdId,
                email,
                req.note() == null || req.note().isBlank() ? null : req.note().trim(),
                newToken(),
                RefreshSessionService.sha256Hex(code),
                callerId,
                Instant.now().plus(invitationProperties.ttl()));
        invitations.save(invitation);
        sendEmailBestEffort(invitation, code);
        return new CreatedInvitation(invitation, code);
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
     * Acceptatie (API.md §3, v0.1.17 — zelfde regels als de wachtwoord-reset):
     * <ol>
     *   <li>Machtiging: {@code {token}} (link/QR) óf {@code {code, email}} —
     *       de code moet tot <b>dit</b> e-mailadres horen (code van ander
     *       adres → zelfde 404, géén leak).</li>
     *   <li>Onbekend/introkken → 404, verlopen → 410, al gebruikt → 409.</li>
     *   <li>De <b>aanroeper</b> ({@code X-User-Id}, uit de gateway) wordt als
     *       MEMBER lid van het huishouden — er wordt géén account aangemaakt;
     *       al lid → 409.</li>
     * </ol>
     * Retour: login-payload (tokens voor het uitgenodigde huishouden), zodat
     * de app direct doorgaat — zelfde vorm als {@code POST /auth/login}.
     */
    @Transactional
    public LoginResponse accept(String callerId, AcceptInvitationRequest req) {
        Invitation invitation = resolveInvitation(req);
        if (invitation.getStatus() == InvitationStatus.REVOKED) {
            throw new ApiException(404, "RESOURCE_NOT_FOUND", "Onbekende uitnodiging.");
        }
        if (invitation.getStatus() == InvitationStatus.ACCEPTED) {
            throw new ApiException(409, "CONFLICT", "Deze uitnodiging is al gebruikt.");
        }
        if (invitation.getExpiresAt().isBefore(Instant.now())) {
            throw new ApiException(410, "GONE", "Deze uitnodiging is verlopen.");
        }

        User caller = users.findById(callerId)
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Onbekende gebruiker."));
        linkMembership(invitation.getHouseholdId(), caller, invitation);
        return authService.issueForUser(caller, invitation.getHouseholdId());
    }

    /**
     * Machtiging opzoeken: de link-token (deep link/QR) óf de 6-cijferige
     * code mét e-mailbinding (zelfde regels en 404-meldingen als de
     * reset-flow — een code van een ander adres onthult niets).
     */
    private Invitation resolveInvitation(AcceptInvitationRequest req) {
        if (req.hasToken()) {
            return invitations.findByToken(req.token().trim())
                    .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                            "Onbekende uitnodiging."));
        }
        if (req.hasCodeAndEmail()) {
            return invitations.findByCodeHash(RefreshSessionService.sha256Hex(req.code().trim()))
                    .filter(inv -> normalizeEmail(req.email()).equals(inv.getEmail()))
                    .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                            "Deze code is niet (meer) geldig. Vul de meest recente code uit "
                                    + "de uitnodigings-e-mail in of laat je opnieuw uitnodigen."));
        }
        throw new ApiException(400, "VALIDATION_ERROR",
                "Geef een uitnodigingstoken óf een 6-cijferige code met e-mailadres mee.");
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
     * E-mail via de mail-service (API.md §9, dunne SMTP-relay). Best-effort:
     * de uitnodiging is al vastgelegd — een storing in de relay mag de aanmaak
     * niet laten mislukken (zelfde regel als de reset-flow). De inhoud komt
     * uit de template {@code invitation} (v0.1.17): de link
     * {@code {BASE_URL}/invite/{token}}, een QR-code van dezelfde link én de
     * 6-cijferige code — zelfde opbouw als de reset-e-mail.
     */
    private void sendEmailBestEffort(Invitation invitation, String code) {
        String link = invitationProperties.baseUrl() + "/invite/" + invitation.getToken();
        String expiry = DateTimeFormatter.ISO_LOCAL_DATE_TIME
                .withZone(ZoneOffset.systemDefault())
                .format(invitation.getExpiresAt());
        Map<String, Object> vars = new HashMap<>();
        vars.put("link", link);
        vars.put("expiry", expiry);
        vars.put("code", code);
        // Optionele notitie: null/leeg → de template laat de regel weg (th:if).
        vars.put("note", invitation.getNote());

        List<MailSendRequest.Attachment> attachments = new ArrayList<>();
        // Logo (kop van de template): inline-bijlage met contentId 'logo'.
        String logoB64 = logoBase64();
        if (logoB64 != null) {
            attachments.add(new MailSendRequest.Attachment(
                    "logo.png", "image/png", "logo", logoB64));
            vars.put("logo", "cid:logo");
        }
        // QR-code: content = dezelfde uitnodigingslink. In de html-body als
        // data-URI én als gewone bijlage (qr.png): sommige providers (o.a.
        // Google) strippen ingebedde data-URI's — dan heeft de ontvanger nog
        // steeds een scaneerbare QR. Een generatiefout laat de e-mail niet
        // mislukken (best-effort): dan ontbreekt de QR gewoon.
        String qrB64 = null;
        try {
            qrB64 = QrPng.toPngBase64(link);
        } catch (Exception e) {
            log.warn("QR-code voor uitnodigings-e-mail naar {} kon niet gegenereerd worden: {}",
                    invitation.getEmail(), e.getMessage());
        }
        if (qrB64 != null) {
            attachments.add(new MailSendRequest.Attachment(
                    "qr.png", "image/png", null, qrB64));
            vars.put("qr", "data:image/png;base64," + qrB64);
        }

        mailClient.sendTemplate(invitation.getEmail(), "invitation", vars,
                attachments.isEmpty() ? null : attachments);
    }

    /**
     * Base64 van het mail-logo (classpath {@value #LOGO_RESOURCE});
     * {@code null} als het ontbreekt of niet leesbaar is — de e-mail gaat
     * dan gewoon zonder logo-kop de deur uit (best-effort, zoals de QR).
     */
    private String logoBase64() {
        try (InputStream in = InvitationService.class
                .getClassLoader().getResourceAsStream(LOGO_RESOURCE)) {
            return in == null ? null : Base64.getEncoder().encodeToString(in.readAllBytes());
        } catch (IOException e) {
            log.warn("Logo {} kon niet gelezen worden: {}", LOGO_RESOURCE, e.getMessage());
            return null;
        }
    }

    /** Nieuwe uitnodigingstoken: 256 bit, base64url (URL- en JSON-veilig). */
    private String newToken() {
        byte[] bytes = new byte[32];
        random.nextBytes(bytes);
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }

    /** Nieuwe 6-cijferige code (v0.1.17): 000000–999999, SecureRandom. */
    private String newCode() {
        return String.format("%06d", random.nextInt(1_000_000));
    }

    private static String normalizeEmail(String email) {
        return email.trim().toLowerCase(Locale.ROOT);
    }

    /**
     * Retour van {@link #create}: de uitnodiging mét de plaintext-code. De
     * code is géén contract-element (de controller stuurt hem niet weg) —
     * integratietests lezen hem vandaar, want de e-mail komt in de testomgeving
     * niet aan (zelfde patroon als de reset-flow).
     */
    public record CreatedInvitation(Invitation invitation, String code) {
    }
}
