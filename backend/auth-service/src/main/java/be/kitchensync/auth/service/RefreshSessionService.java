package be.kitchensync.auth.service;

import be.kitchensync.auth.domain.RefreshSession;
import be.kitchensync.auth.repository.RefreshSessionRepository;
import be.kitchensync.auth.web.ApiException;
import org.springframework.transaction.annotation.Transactional;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.time.Instant;
import java.util.Base64;
import java.util.UUID;

/**
 * Roterende refresh-tokens met reuse-detectie (API.md §2.1):
 *
 * <ul>
 *   <li>Elke token = 256-bit {@link SecureRandom}; alleen de SHA-256-hash wordt bewaard.</li>
 *   <li>Elke refresh roteert: oude rij {@code replacedAt}, nieuwe rij met nieuwe token.</li>
 *   <li>Een al-roterede token die opnieuw wordt gepresenteerd ⇒ <b>alle</b>
 *       sessies van die user+huishouden worden ingetrokken → 401 SESSION_COMPROMISED.</li>
 *   <li>Verlopen / onbekend / mismatch → 401 (SESSION_EXPIRED / UNAUTHENTICATED).</li>
 * </ul>
 */
public class RefreshSessionService {

    private final RefreshSessionRepository sessions;
    private final long refreshTokenTtlSeconds;
    private final SecureRandom random = new SecureRandom();

    public RefreshSessionService(RefreshSessionRepository sessions, long refreshTokenTtlSeconds) {
        this.sessions = sessions;
        this.refreshTokenTtlSeconds = refreshTokenTtlSeconds;
    }

    /** Nieuwe opaque token: 256 bit, base64url (veilig als JSON-waarde en header-waarde). */
    public String newToken() {
        byte[] bytes = new byte[32];
        random.nextBytes(bytes);
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }

    @Transactional
    public String issue(String userId, String householdId) {
        String token = newToken();
        Instant now = Instant.now();
        sessions.save(new RefreshSession(
                UUID.randomUUID().toString(), userId, householdId,
                sha256Hex(token), now, now.plusSeconds(refreshTokenTtlSeconds)));
        return token;
    }

    /**
     * Valideert + roteert. Geeft de nieuwe token terug; gooit {@link ApiException}
     * (401) bij onbekend/verlopen/mismatch/reuse.
     *
     * <p>Opzettelijk **geen** {@code @Transactional} hier: elke repository-stap
     * commit in zijn eigen transactie. Belangrijk bij reuse-detectie: de
     * invalidering moet overleven de exception die daarna volgt (een omvattende
     * transactie zou anders terugdraaien en de sessies alsnog levend laten).
     */
    /**
     * {@code householdId} = {@code null} voor een setup-sessie (user zonder
     * actief huishouden; API.md §2.1) — de lineage van de sessie matcht dan
     * op "user + geen huishouden".
     */
    public String rotate(String userId, String householdId, String presentedRefreshToken) {
        String hash = sha256Hex(presentedRefreshToken);
        RefreshSession session = sessions.findByTokenHash(hash)
                .orElseThrow(() -> new ApiException(401, "UNAUTHENTICATED",
                        "De sessie is niet (meer) geldig — log opnieuw in."));

        if (!session.getUserId().equals(userId)
                || !java.util.Objects.equals(session.getHouseholdId(), householdId)) {
            // Token hoort bij een andere user/huishoudenscombinatie dan de claims.
            throw new ApiException(401, "UNAUTHENTICATED",
                    "De refresh token past niet bij deze sessie.");
        }

        if (session.getReplacedAt() != null) {
            // REUSE: al-roterede token wordt opnieuw gepresenteerd →
            // invalideer alle sessies van deze user+huishouden (committed,
            // onafhankelijk van de exception die hierna volgt).
            if (householdId == null) {
                sessions.deleteSetupSessionsByUserId(userId);
            } else {
                sessions.deleteByUserIdAndHouseholdId(userId, householdId);
            }
            throw new ApiException(401, "SESSION_COMPROMISED",
                    "Een hergebruikte refresh token is gedetecteerd; je bent op alle apparaten uitgelogd.");
        }

        if (session.getExpiresAt().isBefore(Instant.now())) {
            throw new ApiException(401, "SESSION_EXPIRED",
                    "Je sessie is verlopen — log opnieuw in.");
        }

        session.markReplaced(Instant.now());
        sessions.save(session);
        return issue(userId, householdId);
    }

    /** Logout: alle refresh-sessies van user+huishouden verwijderen. */
    @Transactional
    public void revoke(String userId, String householdId) {
        sessions.deleteByUserIdAndHouseholdId(userId, householdId);
    }

    /** Logout van een setup-sessie (geen actief huishouden). */
    @Transactional
    public void revokeSetup(String userId) {
        sessions.deleteSetupSessionsByUserId(userId);
    }

    /**
     * Wachtwoord-reset (API.md v0.1.4): het wachtwoord is bekend aan een
     * ander — **alle** sessies van de user (elk huishouden + setup) intrekken,
     * zodat op elk apparaat opnieuw ingelogd moet worden.
     */
    @Transactional
    public void revokeAllForUser(String userId) {
        sessions.deleteAllByUserId(userId);
    }

    static String sha256Hex(String token) {
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            byte[] hash = digest.digest(token.getBytes(StandardCharsets.UTF_8));
            StringBuilder sb = new StringBuilder(hash.length * 2);
            for (byte b : hash) {
                sb.append(Character.forDigit((b >> 4) & 0xF, 16));
                sb.append(Character.forDigit(b & 0xF, 16));
            }
            return sb.toString();
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException("SHA-256 ontbreekt in de runtime", e);
        }
    }
}
