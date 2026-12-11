package be.kitchensync.gateway;

import be.kitchensync.gateway.jwt.JwtVerifier;

import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.PublicKey;
import java.time.Duration;
import java.util.Base64;

/**
 * Test-RS256-keypair + token-uitreiking (zelfde jjwt-stack als auth-service).
 * De publieke PEM wordt als {@code auth.jwt.public-key} naar de context
 * gegeven; tokens worden met de private helft ondertekend.
 */
public final class TestKeys {

    public static final KeyPair KEYPAIR = generate();
    public static final String PUBLIC_PEM = toPublicPem(KEYPAIR.getPublic());
    public static final String ISSUER = "kitchensync";

    private TestKeys() {
    }

    private static KeyPair generate() {
        try {
            KeyPairGenerator generator = KeyPairGenerator.getInstance("RSA");
            generator.initialize(2048);
            return generator.generateKeyPair();
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private static String toPublicPem(PublicKey key) {
        byte[] der = key.getEncoded();
        String base64 = Base64.getMimeEncoder(64, "\n".getBytes()).encodeToString(der);
        return "-----BEGIN PUBLIC KEY-----\n" + base64 + "\n-----END PUBLIC KEY-----\n";
    }

    public static String validToken(String userId, String householdId, String role) {
        return token(ISSUER, userId, householdId, role, Duration.ofMinutes(15));
    }

    public static String expiredToken(String userId, String householdId, String role) {
        return token(ISSUER, userId, householdId, role, Duration.ofMinutes(-5));
    }

    /** Setup-token: geldig, maar ZONDER householdId/householdRole-claims (API.md §2.1). */
    public static String setupToken(String userId) {
        return token(ISSUER, userId, null, null, Duration.ofMinutes(15));
    }

    /** Verlopen setup-token (voor het refresh-pad). */
    public static String expiredSetupToken(String userId) {
        return token(ISSUER, userId, null, null, Duration.ofMinutes(-5));
    }

    public static String wrongIssuerToken(String userId, String householdId, String role) {
        return token("ander-issuer", userId, householdId, role, Duration.ofMinutes(15));
    }

    private static String token(String issuer, String userId, String householdId, String role, Duration ttl) {
        return JwtVerifier.issueTestToken(issuer, KEYPAIR.getPrivate(), userId, householdId, role, ttl);
    }
}
