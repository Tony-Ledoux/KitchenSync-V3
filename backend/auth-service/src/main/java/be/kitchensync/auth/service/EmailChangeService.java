package be.kitchensync.auth.service;

import be.kitchensync.auth.config.EmailChangeProperties;
import be.kitchensync.auth.domain.EmailChangeToken;
import be.kitchensync.auth.domain.User;
import be.kitchensync.auth.repository.EmailChangeTokenRepository;
import be.kitchensync.auth.repository.UserRepository;
import be.kitchensync.auth.web.ApiException;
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
 * E-mailadres wijzigen via verificatie (API.md §3, v0.1.13). Nabootst de
 * wachtwoord-reset-flow 1-op-1, met twee bewust andere regels:
 *
 * <ol>
 *   <li>{@code request(userId, newEmail)} — hier wél een <b>echte
 *       bestaan-check</b> (bewuste afwijking van de anti-lek-regel van de
 *       reset-flow): het nieuwe adres is al in gebruik → directe
 *       {@code 409 CONFLICT}; het huidige adres → {@code 400}. Anders:
 *       record (TTL, éénmalig; in de DB alleen de SHA-256-hashes van de
 *       link-token én van de 6-cijferige code) + e-mail naar het
 *       <b>nieuwe</b> adres (best-effort — een relay-storing laat het
 *       request niet mislukken). De e-mail bevat de verificatie-link
 *       én de 6-cijferige code.</li>
 *   <li>{@code verifyCode(newEmail, code)} — de <b>code en het nieuwe
 *       e-mailadres samen</b> maken de machtiging: de code wordt alleen
 *       geaccepteerd als ze tot <b>dit</b> adres hoort (een code van een
 *       ander adres faalt met dezelfde 404). Bij een match wordt een
 *       verse high-entropy token gemint en teruggegeven (de 6-cijferige
 *       code komt dus nooit direct als machtiging terecht).</li>
 *   <li>{@code confirm(token)} — de token (deep-link óf gemitte
 *       code-token) wordt gevalideerd (onbekend 404 · verlopen 410 ·
 *       al gebruikt 409), de e-mail gewijzigd, het record gebruikt
 *       gemarkeerd, en <b>alle</b> refresh-sessies van de user
 *       ingetrokken (de e-mail is de login-identiteit → op elk apparaat
 *       opnieuw inloggen, exact zoals bij de wachtwoord-reset).
 *       Re-check op het moment van confirm: het nieuwe adres is
 *       intussen ingepakt → {@code 409}.</li>
 *   <li>{@code status(token)} — read-only statuscheck: de app toont een
 *       al-gebruikte of verlopen machtiging vóórdat de user bevestigt
 *       (zelfde regels en codes als {@code confirm}).</li>
 * </ol>
 *
 * <p>Tenancy: de userId komt uitsluitend uit de gateway-header
 * {@code X-User-Id} (AGENTS.md — nooit uit de body).
 */
@Service
public class EmailChangeService {

    private static final Logger log = LoggerFactory.getLogger(EmailChangeService.class);

    /** Logo voor de e-mailkop (inline, cid:logo in de template). */
    private static final String LOGO_RESOURCE = "static/images/logo.png";

    private final UserRepository users;
    private final EmailChangeTokenRepository tokens;
    private final RefreshSessionService refreshSessions;
    private final EmailChangeProperties properties;
    private final MailClient mailClient;
    private final SecureRandom random = new SecureRandom();

    public EmailChangeService(UserRepository users,
                              EmailChangeTokenRepository tokens,
                              RefreshSessionService refreshSessions,
                              EmailChangeProperties properties,
                              MailClient mailClient) {
        this.users = users;
        this.tokens = tokens;
        this.refreshSessions = refreshSessions;
        this.properties = properties;
        this.mailClient = mailClient;
    }

    /**
     * De teruggegeven token en code zijn géén contract-elementen (de
     * controller stuurt ze niet weg); integratietests lezen ze vandaar,
     * omdat de e-mail in de testomgeving niet aankomt.
     */
    @Transactional
    public CreatedChange request(String userId, String newEmailRaw) {
        User user = users.findById(userId)
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Deze gebruiker bestaat niet (buiten jouw tenant)."));
        String newEmail = normalizeEmail(newEmailRaw);
        if (newEmail.equals(user.getEmail())) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "Dit e-mailadres is al het adres van je account — er is niets om te wijzigen.");
        }
        // Bewuste afwijking van de reset-flow (anti-lek): de user wil hier
        // direct weten of het nieuwe adres al in gebruik is.
        if (users.existsByEmail(newEmail)) {
            throw new ApiException(409, "CONFLICT",
                    "Dit e-mailadres is al in gebruik.");
        }
        // Een nieuw request vervangt het actieve record: er is max één
        // actief (ongebruikt) record per user.
        tokens.deleteAllByUserIdAndUsedAtIsNull(user.getId());
        String token = newToken();
        String code = newCode();
        tokens.save(new EmailChangeToken(
                UUID.randomUUID().toString(),
                user.getId(),
                user.getEmail(),
                newEmail,
                RefreshSessionService.sha256Hex(token),
                RefreshSessionService.sha256Hex(code),
                Instant.now().plus(properties.ttl())));
        sendEmailBestEffort(newEmail, token, code);
        return new CreatedChange(user.getId(), user.getEmail(), newEmail, token, code);
    }

    /**
     * Read-only statuscheck (v0.1.13): zelfde regels en Nederlandse
     * foutmessages als {@link #confirm} (onbekend 404 · verlopen 410 ·
     * al gebruikt 409), maar géén effect — de app toont een
     * al-gebruikte of verlopen machtiging vóórdat de user bevestigt.
     * De token is de deep-link-token óf de gemitte code-token (zelfde
     * regels als {@code confirm}).
     */
    public void status(String token) {
        resolveForConfirm(token);
    }

    /**
     * Code-check met e-mailbinding: de <b>code én het nieuwe adres samen</b>
     * gelden als machtiging (zelfde binding-patroon als password-reset
     * v0.1.8). De code wordt geaccepteerd als ze geldig is (niet gebruikt,
     * niet verlopen) <b>en</b> tot dit adres hoort. Een code van een ander
     * adres faalt met dezelfde 404 als een onbekende code (géén leak van
     * welk deel faalde).
     *
     * <p>Bij een match wordt een verse high-entropy token gemint en
     * teruggegeven; de app gebruikt die voor {@link #confirm} (zelfde pad
     * als de deep link). De 6-cijferige code (lage entropie) komt dus
     * nooit direct als machtiging voor de wijziging terecht.
     */
    @Transactional
    public String verifyCode(String newEmailRaw, String code) {
        String newEmail = normalizeEmail(newEmailRaw);
        EmailChangeToken change = tokens.findByCodeHash(RefreshSessionService.sha256Hex(code))
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Deze code is niet (meer) geldig. Vul de meest recente code uit de "
                                + "verificatie-e-mail in of vraag een nieuwe aan."));
        if (change.isUsed()) {
            throw new ApiException(409, "CONFLICT",
                    "Deze code is al gebruikt — vraag een nieuwe aan.");
        }
        if (change.isExpired()) {
            throw new ApiException(410, "GONE",
                    "Deze code is verlopen — vraag een nieuwe aan.");
        }
        // E-mailbinding: de code moet tot dit (nieuwe) adres horen.
        // Gelijke 404-melding als een onbekende code → geen leak.
        if (!newEmail.equals(change.getNewEmail())) {
            throw new ApiException(404, "RESOURCE_NOT_FOUND",
                    "Deze code is niet (meer) geldig. Vul de meest recente code uit de "
                            + "verificatie-e-mail in of vraag een nieuwe aan.");
        }
        // Verse high-entropy token minten en als hash vastleggen — de app
        // gebruikt die voor confirm (zelfde validatiepad als de link).
        String confirmToken = newToken();
        change.setConfirmTokenHash(RefreshSessionService.sha256Hex(confirmToken));
        tokens.save(change);
        return confirmToken;
    }

    /**
     * Eénmalige bevestiging: e-mailadres gewijzigd + record gebruikt +
     * alle refresh-sessies van de user ingetrokken (de e-mail is de
     * login-identiteit → op elk apparaat opnieuw inloggen). De token is
     * de deep-link-token óf de gemitte code-token — één record, éénmalig.
     */
    @Transactional
    public void confirm(String token) {
        EmailChangeToken change = resolveForConfirm(token);
        User user = users.findById(change.getUserId())
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Deze link is niet (meer) geldig."));

        // Re-check op het moment van bevestiging: het adres kan tussen het
        // request en nu ingepakt zijn (register op dat adres).
        if (users.existsByEmail(change.getNewEmail())) {
            throw new ApiException(409, "CONFLICT",
                    "Dit e-mailadres is intussen al in gebruik — kies een ander adres.");
        }

        user.changeEmail(change.getNewEmail());
        users.save(user);
        change.markUsed(Instant.now());
        tokens.save(change);
        // De e-mail is de login-identiteit: elke actieve sessie is verdacht.
        refreshSessions.revokeAllForUser(user.getId());
    }

    public record CreatedChange(String userId, String oldEmail, String newEmail,
                                String token, String code) {
    }

    // ── Helpers ────────────────────────────────────────────────────────

    /**
     * Token opzoeken + valideren voor {@link #confirm} en {@link #status}:
     * de deep-link-token óf de gemitte code-token — dezelfde regels en
     * codes.
     */
    private EmailChangeToken resolveForConfirm(String token) {
        String hash = RefreshSessionService.sha256Hex(token);
        EmailChangeToken change = tokens.findByTokenHash(hash)
                .or(() -> tokens.findByConfirmTokenHash(hash))
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Deze link is niet (meer) geldig."));
        if (change.isUsed()) {
            throw new ApiException(409, "CONFLICT",
                    "Deze link is al gebruikt — vraag een nieuwe aan.");
        }
        if (change.isExpired()) {
            throw new ApiException(410, "GONE",
                    "Deze link is verlopen — vraag een nieuwe aan.");
        }
        return change;
    }

    /**
     * Verificatie-e-mail via de mail-service (API.md §9, dunne SMTP-relay),
     * naar het <b>nieuwe</b> adres. Best-effort: het record is al
     * vastgelegd — een storing in de relay mag het request niet laten
     * mislukken (de gebruiker kan immers "opnieuw aanvragen"). De inhoud
     * komt uit de template {@code email-change}: de verificatie-link
     * ({@code {BASE_URL}/verify-email/{token}}) en de 6-cijferige code.
     */
    private void sendEmailBestEffort(String newEmail, String token, String code) {
        String link = properties.baseUrl() + "/verify-email/" + token;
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

        mailClient.sendTemplate(newEmail, "email-change", vars,
                attachments.isEmpty() ? null : attachments);
    }

    /**
     * Base64 van het mail-logo (classpath {@value #LOGO_RESOURCE});
     * {@code null} als het ontbreekt of niet leesbaar is — de e-mail gaat
     * dan gewoon zonder logo-kop de deur uit (best-effort, zoals de QR).
     */
    private String logoBase64() {
        try (InputStream in = EmailChangeService.class
                .getClassLoader().getResourceAsStream(LOGO_RESOURCE)) {
            return in == null ? null : Base64.getEncoder().encodeToString(in.readAllBytes());
        } catch (IOException e) {
            log.warn("Logo {} kon niet gelezen worden: {}", LOGO_RESOURCE, e.getMessage());
            return null;
        }
    }

    /** Nieuw wijziging-token: 256 bit, base64url (URL- en JSON-veilig). */
    private String newToken() {
        byte[] bytes = new byte[32];
        random.nextBytes(bytes);
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }

    /** Nieuwe 6-cijferige code: 000000–999999, SecureRandom. */
    private String newCode() {
        return String.format("%06d", random.nextInt(1_000_000));
    }

    private static String normalizeEmail(String email) {
        return email.trim().toLowerCase(Locale.ROOT);
    }
}
