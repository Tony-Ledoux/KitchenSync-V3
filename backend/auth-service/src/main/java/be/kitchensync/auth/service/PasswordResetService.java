package be.kitchensync.auth.service;

import be.kitchensync.auth.config.PasswordResetProperties;
import be.kitchensync.auth.domain.PasswordResetToken;
import be.kitchensync.auth.domain.User;
import be.kitchensync.auth.repository.PasswordResetTokenRepository;
import be.kitchensync.auth.repository.UserRepository;
import be.kitchensync.auth.util.QrPng;
import be.kitchensync.auth.web.ApiException;
import be.kitchensync.auth.web.dto.MailSendRequest;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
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
 * Wachtwoord vergeten (API.md §3, v0.1.4 + v0.1.8):
 *
 * <ol>
 *   <li>{@code request(email)} — antwoord is <b>altijd identiek</b>
 *       (anti-lek: bestaat het adres niet, dan is de response dezelfde).
 *       Alleen bij een bestaand account wordt een reset-record aangemaakt
 *       (TTL, éénmalig; in de DB alleen de SHA-256-hashes van de link-token
 *       én van de 6-cijferige code) en de e-mail verzonden (best-effort —
 *       een relay-storing laat het request niet mislukken). De e-mail bevat
 *       de reset-link én een QR-code van dezelfde link (v0.1.6) én een
 *       <b>6-cijferige code</b> (v0.1.8 — mens-invoerbaar alternatief).</li>
 *   <li>{@code verifyCode(email, code)} (v0.1.8) — de <b>code en het
 *       e-mailadres samen</b> maken de machtiging: de code wordt alleen
 *       geaccepteerd als ze tot <b>dit</b> e-mailadres hoort (een code van
 *       een ander adres faalt met dezelfde 404). Bij een match <b>mint</b>
 *       de service een verse high-entropy token en stuurt die terug — de
 *       app gebruikt die token voor {@code confirm}, exact zoals bij de
 *       link/QR. De 6-cijferige code (lage entropie) komt dus nooit direct
 *       als machtiging voor het wachtwoordwisselen terecht.</li>
 *   <li>{@code confirm(token, newPassword)} — de token (link/QR óf de
 *       gemitte code-token) wordt gevalideerd (onbekend 404 · verlopen 410 ·
 *       al gebruikt 409), het wachtwoord gewijzigd, het record gebruikt
 *       gemarkeerd, en <b>alle</b> refresh-sessies van de user ingetrokken
 *       (de wachtwoord-kennis is overgenomen → op elk apparaat opnieuw
 *       inloggen).</li>
 *   <li>{@code status(token)} (v0.1.5) — read-only statuscheck: de app toont
 *       een al-gebruikte of verlopen machtiging vóórdat de user een nieuw
 *       wachtwoord intypt. De token is de link-token óf de gemitte
 *       code-token (zelfde regels als {@code confirm}).</li>
 * </ol>
 */
@Service
public class PasswordResetService {

    private static final Logger log = LoggerFactory.getLogger(PasswordResetService.class);

    /** Het enige wat de client ziet — identiek voor bekend én onbekend adres. */
    public static final String REQUEST_MESSAGE =
            "Als dit e-mailadres aan een account is gekoppeld, is er een e-mail "
                    + "met een link gestuurd om je wachtwoord te resetten.";

    /** Logo voor de e-mailkop (inline, cid:logo in de template). */
    private static final String LOGO_RESOURCE = "static/images/logo.png";

    private final UserRepository users;
    private final PasswordResetTokenRepository tokens;
    private final RefreshSessionService refreshSessions;
    private final PasswordResetProperties properties;
    private final MailClient mailClient;
    private final BCryptPasswordEncoder passwordEncoder = new BCryptPasswordEncoder();
    private final SecureRandom random = new SecureRandom();

    public PasswordResetService(UserRepository users,
                                PasswordResetTokenRepository tokens,
                                RefreshSessionService refreshSessions,
                                PasswordResetProperties properties,
                                MailClient mailClient) {
        this.users = users;
        this.tokens = tokens;
        this.refreshSessions = refreshSessions;
        this.properties = properties;
        this.mailClient = mailClient;
    }

    /**
     * {@code null} als er geen account met dit e-mailadres bestaat — de
     * controller antwoordt in beide gevallen hetzelfde (anti-lek). De
     * teruggegeven token en code zijn géén contract-elementen (de controller
     * stuurt ze niet weg); integratietests lezen ze vandaar, omdat de e-mail
     * in de testomgeving niet aankomt.
     */
    @Transactional
    public CreatedReset request(String emailRaw) {
        User user = users.findByEmail(normalizeEmail(emailRaw)).orElse(null);
        if (user == null) {
            return null;
        }
        // Een nieuw request vervangt het actieve record: er is max één
        // actief (ongebruikt) record per user.
        tokens.deleteAllByUserIdAndUsedAtIsNull(user.getId());
        String token = newToken();
        String code = newCode();
        tokens.save(new PasswordResetToken(
                UUID.randomUUID().toString(),
                user.getId(),
                RefreshSessionService.sha256Hex(token),
                RefreshSessionService.sha256Hex(code),
                Instant.now().plus(properties.ttl())));
        sendEmailBestEffort(user.getEmail(), token, code);
        return new CreatedReset(user.getId(), token, code);
    }

    /**
     * Read-only statuscheck (API.md v0.1.5): zelfde regels en Nederlandse
     * foutmessages als {@link #confirm} (onbekend 404 · verlopen 410 · al
     * gebruikt 409), maar géén effect — de app toont een al-gebruikte of
     * verlopen machtiging vóórdat de gebruiker een nieuw wachtwoord intypt.
     *
     * <p>De token is de link-token (deep link/QR) óf de gemitte code-token
     * (v0.1.8): dezelfde resolve-regels als {@link #confirm}, want het
     * reset-scherm gebruikt beide paden.
     */
    public void status(String token) {
        resolveForConfirm(token);
    }

    /**
     * Code-check met e-mailbinding (API.md v0.1.8): de <b>code én het
     * e-mailadres samen</b> gelden als machtiging. De code wordt geaccepteerd
     * als ze geldig is (niet gebruikt, niet verlopen) <b>en</b> tot dit
     * e-mailadres hoort. Een code van een ander adres faalt met dezelfde
     * 404 als een onbekende code (géén leak van welk deel faalde).
     *
     * <p>Bij een match wordt een verse high-entropy token gemint en teruggegeven;
     * de app gebruikt die voor {@link #confirm} (zelfde pad als de link/QR).
     * De mint is read-only voor de link: de link-token en de code blijven
     * actief tot {@code confirm} het record afsluit.
     */
    @Transactional
    public String verifyCode(String emailRaw, String code) {
        String email = normalizeEmail(emailRaw);
        PasswordResetToken reset = tokens.findByCodeHash(RefreshSessionService.sha256Hex(code))
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Deze code is niet (meer) geldig. Vul de meest recente code uit de "
                                + "reset-e-mail in of vraag een nieuwe aan."));
        if (reset.isUsed()) {
            throw new ApiException(409, "CONFLICT",
                    "Deze code is al gebruikt — vraag een nieuwe aan.");
        }
        if (reset.isExpired()) {
            throw new ApiException(410, "GONE",
                    "Deze code is verlopen — vraag een nieuwe aan.");
        }
        // E-mailbinding (v0.1.8): de code moet tot dit adres horen.
        // Gelijke 404-melding als een onbekende code → geen leak.
        User owner = users.findById(reset.getUserId()).orElse(null);
        if (owner == null || !email.equals(normalizeEmail(owner.getEmail()))) {
            throw new ApiException(404, "RESOURCE_NOT_FOUND",
                    "Deze code is niet (meer) geldig. Vul de meest recente code uit de "
                            + "reset-e-mail in of vraag een nieuwe aan.");
        }
        // Verse high-entropy token minten en als hash vastleggen — de app
        // gebruikt die voor confirm (zelfde validatiepad als de link).
        String confirmToken = newToken();
        reset.setConfirmTokenHash(RefreshSessionService.sha256Hex(confirmToken));
        tokens.save(reset);
        return confirmToken;
    }

    /**
     * Eénmalige bevestiging: nieuw wachtwoord + record gebruikt + alle
     * sessies ingetrokken. De token is de link-token (deep link/QR) of de
     * gemitte code-token (v0.1.8) — één record, éénmalig.
     */
    @Transactional
    public void confirm(String token, String newPassword) {
        applyReset(resolveForConfirm(token), newPassword);
    }

    private void applyReset(PasswordResetToken reset, String newPassword) {
        User user = users.findById(reset.getUserId())
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Deze link is niet (meer) geldig."));

        user.changePasswordHash(passwordEncoder.encode(newPassword));
        users.save(user);
        reset.markUsed(Instant.now());
        tokens.save(reset);
        // De wachtwoord-kennis is overgenomen: elke actieve sessie is verdacht.
        refreshSessions.revokeAllForUser(user.getId());
    }

    public record CreatedReset(String userId, String token, String code) {
    }

    // ── Helpers ────────────────────────────────────────────────────────

    /**
     * Token opzoeken + valideren voor {@link #confirm} en {@link #status}:
     * de link-token (deep link/QR) óf de gemitte code-token (v0.1.8) —
     * dezelfde regels en codes.
     */
    private PasswordResetToken resolveForConfirm(String token) {
        String hash = RefreshSessionService.sha256Hex(token);
        PasswordResetToken reset = tokens.findByTokenHash(hash)
                .or(() -> tokens.findByConfirmTokenHash(hash))
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Deze link is niet (meer) geldig."));
        if (reset.isUsed()) {
            throw new ApiException(409, "CONFLICT",
                    "Deze link is al gebruikt — vraag een nieuwe aan.");
        }
        if (reset.isExpired()) {
            throw new ApiException(410, "GONE",
                    "Deze link is verlopen — vraag een nieuwe aan.");
        }
        return reset;
    }

    /**
     * Reset-e-mail via de mail-service (API.md §9, dunne SMTP-relay).
     * Best-effort: het record is al vastgelegd — een storing in de relay mag
     * het request niet laten mislukken (de gebruiker kan immers "opnieuw
     * aanvragen"). De inhoud komt uit de template
     * {@code password-reset} (v0.1.10): de reset-link, een QR-code van
     * dezelfde link (v0.1.6) en de 6-cijferige code (v0.1.8).
     */
    private void sendEmailBestEffort(String email, String token, String code) {
        String link = properties.baseUrl() + "/reset-password/" + token;
        String expiry = DateTimeFormatter.ISO_LOCAL_DATE_TIME
                .withZone(ZoneOffset.systemDefault())
                .format(Instant.now().plus(properties.ttl()));
        Map<String, Object> vars = new HashMap<>();
        vars.put("link", link);
        vars.put("expiry", expiry);
        vars.put("code", code);

        List<MailSendRequest.Attachment> attachments = new ArrayList<>();
        // Logo (kop van de template): inline-bijlage met contentId 'logo',
        // te refereren als cid:logo. Ontbreekt het bestand, dan laat de
        // template de kop eruit (th:if="${logo != null}").
        String logoB64 = logoBase64();
        if (logoB64 != null) {
            attachments.add(new MailSendRequest.Attachment(
                    "logo.png", "image/png", "logo", logoB64));
            vars.put("logo", "cid:logo");
        }
        // QR-code (API.md v0.1.6): content = dezelfde reset-link. In de
        // html-body als data-URI én als <b>gewone bijlage</b> (qr.png,
        // géén contentId): sommige providers (o.a. Google) strippen
        // ingebedde data-URI's — dan heeft de ontvanger nog steeds een
        // scaneerbare QR. Een generatiefout laat de e-mail niet mislukken
        // (best-effort): dan ontbreekt de QR gewoon.
        String qrB64 = null;
        try {
            qrB64 = QrPng.toPngBase64(link);
        } catch (Exception e) {
            log.warn("QR-code voor reset-e-mail naar {} kon niet gegenereerd worden: {}",
                    email, e.getMessage());
        }
        if (qrB64 != null) {
            attachments.add(new MailSendRequest.Attachment(
                    "qr.png", "image/png", null, qrB64));
            vars.put("qr", "data:image/png;base64," + qrB64);
        }

        mailClient.sendTemplate(email, "password-reset", vars,
                attachments.isEmpty() ? null : attachments);
    }

    /**
     * Base64 van het mail-logo (classpath {@value #LOGO_RESOURCE});
     * {@code null} als het ontbreekt of niet leesbaar is — de e-mail gaat
     * dan gewoon zonder logo-kop de deur uit (best-effort, zoals de QR).
     */
    private String logoBase64() {
        try (InputStream in = PasswordResetService.class
                .getClassLoader().getResourceAsStream(LOGO_RESOURCE)) {
            return in == null ? null : Base64.getEncoder().encodeToString(in.readAllBytes());
        } catch (IOException e) {
            log.warn("Logo {} kon niet gelezen worden: {}", LOGO_RESOURCE, e.getMessage());
            return null;
        }
    }

    /** Nieuw reset-token: 256 bit, base64url (URL- en JSON-veilig). */
    private String newToken() {
        byte[] bytes = new byte[32];
        random.nextBytes(bytes);
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }

    /** Nieuwe 6-cijferige code (v0.1.8): 000000–999999, SecureRandom. */
    private String newCode() {
        return String.format("%06d", random.nextInt(1_000_000));
    }

    private static String normalizeEmail(String email) {
        return email.trim().toLowerCase(Locale.ROOT);
    }
}
