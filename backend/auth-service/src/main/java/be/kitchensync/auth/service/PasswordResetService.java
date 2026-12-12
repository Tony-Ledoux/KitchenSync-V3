package be.kitchensync.auth.service;

import be.kitchensync.auth.config.PasswordResetProperties;
import be.kitchensync.auth.domain.PasswordResetToken;
import be.kitchensync.auth.domain.User;
import be.kitchensync.auth.repository.PasswordResetTokenRepository;
import be.kitchensync.auth.repository.UserRepository;
import be.kitchensync.auth.util.QrPng;
import be.kitchensync.auth.web.ApiException;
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
import java.util.Locale;
import java.util.UUID;

/**
 * Wachtwoord vergeten (API.md §3, v0.1.4):
 *
 * <ol>
 *   <li>{@code request(email)} — antwoord is <b>altijd identiek</b>
 *       (anti-lek: bestaat het adres niet, dan is de response dezelfde).
 *       Alleen bij een bestaand account wordt een reset-token aangemaakt
 *       (TTL, éénmalig, SHA-256-hash in DB) en de e-mail verzonden
 *       (best-effort — SMTP-storing laat het request niet mislukken).
 *       De e-mail bevat de reset-link én een QR-code van dezelfde link
 *       (v0.1.6 — scannen opent de deep link in de app).</li>
 *   <li>{@code confirm(token, newPassword)} — de link wordt gevalideerd
 *       (onbekend 404 · verlopen 410 · al gebruikt 409), het wachtwoord
 *       gewijzigd, het token gebruikt gemarkeerd, en <b>alle</b>
 *       refresh-sessies van de user ingetrokken (de wachtwoord-kennis
 *       is overgenomen → op elk apparaat opnieuw inloggen).</li>
 *   <li>{@code status(token)} (v0.1.5) — dezelfde validatie als
 *       {@code confirm} maar <b>read-only</b> (geen effect, link wordt niet
 *       opgebruikt): de app mag de link valideren vóórdat de user een nieuw
 *       wachtwoord intypt (al-gebruikte link → fout vóór invoer).</li>
 * </ol>
 */
@Service
public class PasswordResetService {

    private static final Logger log = LoggerFactory.getLogger(PasswordResetService.class);

    /** Het enige wat de client ziet — identiek voor bekend én onbekend adres. */
    public static final String REQUEST_MESSAGE =
            "Als dit e-mailadres aan een account is gekoppeld, is er een e-mail "
                    + "met een link gestuurd om je wachtwoord te resetten.";

    private final UserRepository users;
    private final PasswordResetTokenRepository tokens;
    private final RefreshSessionService refreshSessions;
    private final PasswordResetProperties properties;
    private final JavaMailSender mailSender;
    private final BCryptPasswordEncoder passwordEncoder = new BCryptPasswordEncoder();
    private final SecureRandom random = new SecureRandom();

    public PasswordResetService(UserRepository users,
                                PasswordResetTokenRepository tokens,
                                RefreshSessionService refreshSessions,
                                PasswordResetProperties properties,
                                JavaMailSender mailSender) {
        this.users = users;
        this.tokens = tokens;
        this.refreshSessions = refreshSessions;
        this.properties = properties;
        this.mailSender = mailSender;
    }

    /**
     * {@code null} als er geen account met dit e-mailadres bestaat — de
     * controller antwoordt in beide gevallen hetzelfde (anti-lek). De
     * teruggegeven token is géén contract-element (de controller stuurt hem
     * niet weg); integratietests lezen hem vandaar, omdat de e-mail in de
     * testomgeving niet aankomt.
     */
    @Transactional
    public CreatedReset request(String emailRaw) {
        User user = users.findByEmail(normalizeEmail(emailRaw)).orElse(null);
        if (user == null) {
            return null;
        }
        // Een nieuw request vervangt het actieve token: er is max één
        // actief (ongebruikt) token per user.
        tokens.deleteAllByUserIdAndUsedAtIsNull(user.getId());
        String token = newToken();
        tokens.save(new PasswordResetToken(
                UUID.randomUUID().toString(),
                user.getId(),
                RefreshSessionService.sha256Hex(token),
                Instant.now().plus(properties.ttl())));
        sendEmailBestEffort(user.getEmail(), token);
        return new CreatedReset(user.getId(), token);
    }

    /**
     * Read-only statuscheck (API.md v0.1.5): zelfde regels en dezelfde
     * Nederlandse foutmessages als {@link #confirm} (onbekend 404 · verlopen
     * 410 · al gebruikt 409), maar géén effect — de app toont een
     * al-gebruikte/verlopen link dus vóórdat de gebruiker een nieuw
     * wachtwoord intypt.
     */
    public void status(String token) {
        resolveToken(token);
    }

    /** Eénmalige bevestiging: nieuw wachtwoord + token gebruikt + alle sessies ingetrokken. */
    @Transactional
    public void confirm(String token, String newPassword) {
        PasswordResetToken reset = resolveToken(token);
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

    public record CreatedReset(String userId, String token) {
    }

    // ── Helpers ────────────────────────────────────────────────────────

    /**
     * Token opzoeken + valideren (onbekend 404 · al gebruikt 409 · verlopen
     * 410). Gewoon gedeeld door {@link #confirm} en {@link #status}, zodat
     * beide dezelfde regels én dezelfde Nederlandse messages toepassen.
     */
    private PasswordResetToken resolveToken(String token) {
        PasswordResetToken reset = tokens.findByTokenHash(RefreshSessionService.sha256Hex(token))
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
     * Reset-e-mail via de SMTP-server (dev: Mailpit). Best-effort: het token
     * is al vastgelegd — een SMTP-storing mag het request niet laten mislukken
     * (de gebruiker kan immers "opnieuw aanvragen"). De e-mail bevat de
     * reset-link én een QR-code van dezelfde link (v0.1.6 — scannen opent de
     * deep link in de app).
     */
    private void sendEmailBestEffort(String email, String token) {
        String link = properties.baseUrl() + "/reset-password/" + token;
        String expiry = DateTimeFormatter.ISO_LOCAL_DATE_TIME
                .withZone(ZoneOffset.systemDefault())
                .format(Instant.now().plus(properties.ttl()));
        String body = "We hebben een verzoek ontvangen om je KitchenSync-wachtwoord te resetten.\n\n"
                + "Volg deze link (geldig tot " + expiry + "):\n"
                + link + "\n\n"
                + "Of scan de QR-code in deze e-mail met je telefooncamera — die opent dezelfde link.\n\n"
                + "Je bent je hier niet voor aangemeld? Beantwoord deze e-mail dan niet, "
                + "en is je account veilig zodra je je wachtwoord zelf wijzigt.\n\n"
                + "— KitchenSync";

        // QR-code (API.md v0.1.6): content = dezelfde reset-link. Best-effort:
        // een generatiefout mag de e-mail (zonder QR) niet laten mislukken.
        String qrDataUri = null;
        try {
            qrDataUri = "data:image/png;base64," + QrPng.toPngBase64(link);
        } catch (Exception e) {
            log.warn("QR-code voor reset-e-mail naar {} kon niet gegenereerd worden: {}",
                    email, e.getMessage());
        }

        try {
            MimeMessage message = mailSender.createMimeMessage();
            MimeMessageHelper helper = new MimeMessageHelper(message, false, "UTF-8");
            helper.setTo(email);
            helper.setSubject("Wachtwoord resetten — KitchenSync");
            // Multipart/alternative: plain text + (optioneel) HTML met QR.
            helper.setText(body, false);
            if (qrDataUri != null) {
                helper.setText(
                        "<p>We hebben een verzoek ontvangen om je KitchenSync-wachtwoord te resetten.</p>"
                                + "<p>Volg deze link (geldig tot " + expiry + "):</p>"
                                + "<p>" + link + "</p>"
                                + "<p>…of scan de QR-code met je telefooncamera — die opent dezelfde link:</p>"
                                + "<p><img src=\"" + qrDataUri + "\" alt=\"QR-code met de resetlink \" width=\"220\" height=\"220\" style=\"max-width:220px;height:auto;\"/></p>"
                                + "<p>Je bent je hier niet voor aangemeld? Beantwoord deze e-mail dan niet, "
                                + "en is je account veilig zodra je je wachtwoord zelf wijzigt.</p>"
                                + "<p>— KitchenSync</p>", true);
            }
            mailSender.send(message);
        } catch (Exception e) {
            log.warn("Wachtwoord-reset e-mail naar {} kon niet verzonden worden (SMTP): {}",
                    email, e.getMessage());
        }
    }

    /** Nieuw reset-token: 256 bit, base64url (URL- en JSON-veilig). */
    private String newToken() {
        byte[] bytes = new byte[32];
        random.nextBytes(bytes);
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }

    private static String normalizeEmail(String email) {
        return email.trim().toLowerCase(Locale.ROOT);
    }
}
