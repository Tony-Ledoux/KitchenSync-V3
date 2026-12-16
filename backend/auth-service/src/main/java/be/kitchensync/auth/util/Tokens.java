package be.kitchensync.auth.util;

import java.security.SecureRandom;
import java.util.Base64;
import java.util.Locale;

/**
 * Stateless token-/code-/e-mail-helpers, gedeeld door de auth-flows
 * (wachtwoord-reset, uitnodiging, e-mail-wijziging). Vóór deze klasse
 * waren {@code newToken()}/{@code newCode()}/{@code normalizeEmail()}
 * elk 3–4× gedupliceerd in die services.
 */
public final class Tokens {

    private static final SecureRandom RANDOM = new SecureRandom();

    private Tokens() {
    }

    /** Nieuwe high-entropy token: 256 bit, base64url (URL- en JSON-veilig). */
    public static String token() {
        byte[] bytes = new byte[32];
        RANDOM.nextBytes(bytes);
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }

    /** Nieuwe 6-cijferige code (v0.1.8): 000000–999999, SecureRandom. */
    public static String code() {
        return String.format("%06d", RANDOM.nextInt(1_000_000));
    }

    /** E-mailnormalisatie (lookup én e-mailbinding in alle flows). */
    public static String normalizeEmail(String email) {
        return email.trim().toLowerCase(Locale.ROOT);
    }
}
