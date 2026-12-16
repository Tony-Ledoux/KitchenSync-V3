package be.kitchensync.gateway.jwt;

import be.kitchensync.gateway.web.GatewayAuthException;
import io.jsonwebtoken.Claims;
import io.jsonwebtoken.ExpiredJwtException;
import io.jsonwebtoken.JwtException;
import io.jsonwebtoken.Jwts;

import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyFactory;
import java.security.PublicKey;
import java.security.spec.X509EncodedKeySpec;
import java.time.Duration;
import java.time.Instant;
import java.util.Base64;
import java.util.Date;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * RS256-<b>verificatie</b> van access tokens (API.md §2.1) met de
 * <b>publieke</b> key (de private leeft uitsluitend in auth-service,
 * zie {@code scripts/GenerateKeys.java}).
 *
 * <p>Gedeeld door de auth-filter (verificatie + claims) en de rate-limit-filter
 * (user-afleiding voor de limit-key).
 */
public class JwtVerifier {

    /** Een access token met de claims die de gateway voorwaarts stuurt. */
    public record AccessToken(String userId, String householdId, String householdRole,
                              Instant expiresAt, boolean expired) {
    }

    private final PublicKey publicKey;
    private final String issuer;

    public JwtVerifier(String issuer, String publicKeyPem, String publicKeyFile) {
        this.issuer = issuer;
        this.publicKey = loadPublicKey(publicKeyPem, publicKeyFile);
    }

    /**
     * Verifieert signature + issuer en leest de claims. Een token dat
     * <b>verlopen is maar geldig-gehandte</b> wordt geretourneerd met
     * {@code expired=true} — de gateway mag dan het refresh-flow starten.
     * Onherstelbare fouten (signature, formaat, issuer, ontbrekende claims)
     * gooien {@link GatewayAuthException} (401 UNAUTHENTICATED).
     */
    public AccessToken parse(String token) {
        try {
            return toToken(jwtParser().parseSignedClaims(token).getPayload());
        } catch (ExpiredJwtException e) {
            // Signature is nog geldig — claims zijn nog bruikbaar voor de refresh-call.
            AccessToken base = toToken(e.getClaims());
            return new AccessToken(base.userId(), base.householdId(), base.householdRole(),
                    base.expiresAt(), true);
        } catch (JwtException | IllegalArgumentException e) {
            throw new GatewayAuthException(401, "UNAUTHENTICATED",
                    "Ongeldige access token — log opnieuw in.");
        }
    }

    private AccessToken toToken(Claims claims) {
        String userId = claims.getSubject();
        // Setup-sessie (API.md §2.1): geen householdId/householdRole-claims.
        String householdId = claims.get("householdId", String.class);
        String householdRole = claims.get("householdRole", String.class);
        if (userId == null || (householdId == null) != (householdRole == null)) {
            throw new GatewayAuthException(401, "UNAUTHENTICATED",
                    "De access token ontbrijkt vereiste claims.");
        }
        Instant expiresAt = claims.getExpiration() == null ? null : claims.getExpiration().toInstant();
        return new AccessToken(userId, householdId, householdRole, expiresAt,
                expiresAt != null && expiresAt.isBefore(Instant.now()));
    }

    private io.jsonwebtoken.JwtParser jwtParser() {
        return Jwts.parser().verifyWith(publicKey).requireIssuer(issuer).build();
    }

    private static final Pattern PUBLIC_KEY_PATTERN =
            Pattern.compile("-----BEGIN (?:RSA )?PUBLIC KEY-----(.*?)-----END (?:RSA )?PUBLIC KEY-----",
                    Pattern.DOTALL);

    private static PublicKey loadPublicKey(String pem, String file) {
        String content = pem;
        if (content == null || content.isBlank()) {
            if (file == null || file.isBlank()) {
                throw new IllegalStateException(
                        "Geen RS256 public key geconfigureerd — zet JWT_PUBLIC_KEY of "
                                + "JWT_PUBLIC_KEY_FILE (zie scripts/GenerateKeys.java).");
            }
            Path path = Path.of(file).toAbsolutePath();
            if (!Files.exists(path)) {
                throw new IllegalStateException("JWT_PUBLIC_KEY_FILE bestaat niet: " + path);
            }
            try {
                content = Files.readString(path);
            } catch (Exception e) {
                throw new IllegalStateException("Kan JWT_PUBLIC_KEY_FILE niet lezen: " + path, e);
            }
        }
        Matcher matcher = PUBLIC_KEY_PATTERN.matcher(content);
        if (!matcher.find()) {
            throw new IllegalStateException("PEM bevat geen public key (verwacht 'BEGIN PUBLIC KEY').");
        }
        byte[] der = Base64.getMimeDecoder().decode(matcher.group(1));
        try {
            return KeyFactory.getInstance("RSA").generatePublic(new X509EncodedKeySpec(der));
        } catch (Exception e) {
            throw new IllegalStateException("Kan de public key niet parsen (verwacht X.509 / 'BEGIN PUBLIC KEY').", e);
        }
    }

    // ── Testhulp: token-uitspanning met dezelfde jjwt-stack als auth-service ─

    /**
     * Bouwt een (eventueel reeds verlopen) access token — alleen in tests.
     * Met {@code householdId}/{@code role} = {@code null} is het een setup-token
     * (geen huishouden-claims), net als {@code JwtService} in de auth-service.
     */
    public static String issueTestToken(String issuer, java.security.PrivateKey key,
                                        String userId, String householdId, String role,
                                        Duration ttl) {
        Instant now = Instant.now();
        var builder = Jwts.builder().subject(userId);
        if (householdId != null && role != null) {
            builder.claim("householdId", householdId);
            builder.claim("householdRole", role);
        }
        return builder
                .issuer(issuer)
                .issuedAt(Date.from(now))
                .expiration(Date.from(now.plus(ttl)))
                .signWith(key)
                .compact();
    }
}
