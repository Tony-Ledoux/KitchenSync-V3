package be.kitchensync.auth.jwt;

import be.kitchensync.auth.domain.HouseholdRole;
import io.jsonwebtoken.Jwts;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyFactory;
import java.security.PrivateKey;
import java.security.spec.PKCS8EncodedKeySpec;
import java.time.Duration;
import java.time.Instant;
import java.util.Base64;
import java.util.Date;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * RS256-signing van access tokens (API.md §2.1).
 * De **private** key leeft uitsluitend in deze service; de gateway
 * verifieert met de publieke helft (zie `scripts/GenerateKeys.java`).
 *
 * <p>Claims: {@code sub}=userId, {@code householdId}=actief huishouden,
 * {@code householdRole}=OWNER|MEMBER, {@code iss}, {@code iat}, {@code exp}.
 */
public class JwtService {

    private final PrivateKey signingKey;
    private final String issuer;
    private final Duration accessTokenTtl;
    private final Duration refreshTokenTtl;

    public JwtService(String issuer,
                      Duration accessTokenTtl,
                      Duration refreshTokenTtl,
                      String privateKeyPem,
                      String privateKeyFile) {
        this.issuer = issuer;
        this.accessTokenTtl = accessTokenTtl;
        this.refreshTokenTtl = refreshTokenTtl;
        this.signingKey = loadPrivateKey(privateKeyPem, privateKeyFile);
    }

    private static final Pattern PRIVATE_KEY_PATTERN =
            Pattern.compile("-----BEGIN (?:RSA )?PRIVATE KEY-----(.*?)-----END (?:RSA )?PRIVATE KEY-----",
                    Pattern.DOTALL);

    private static PrivateKey loadPrivateKey(String pem, String file) {
        if (pem != null && !pem.isBlank()) {
            return decodePrivateKey(pem);
        }
        if (file != null && !file.isBlank()) {
            Path path = Path.of(file).toAbsolutePath();
            if (!Files.exists(path)) {
                throw new IllegalStateException("JWT_PRIVATE_KEY_FILE bestaat niet: " + path);
            }
            try {
                return decodePrivateKey(Files.readString(path));
            } catch (IOException e) {
                throw new IllegalStateException("Kan JWT_PRIVATE_KEY_FILE niet lezen: " + path, e);
            }
        }
        throw new IllegalStateException(
                "Geen RS256 private key geconfigureerd — zet JWT_PRIVATE_KEY of JWT_PRIVATE_KEY_FILE "
                        + "(zie scripts/GenerateKeys.java).");
    }

    /** PKCS#8 PEM → RSAPrivateKey (pure JDK; jjwt 0.12 heeft geen PemReader). */
    static PrivateKey decodePrivateKey(String pemContent) {
        Matcher matcher = PRIVATE_KEY_PATTERN.matcher(pemContent);
        if (!matcher.find()) {
            throw new IllegalStateException("PEM bevat geen private key (verwacht 'BEGIN PRIVATE KEY').");
        }
        byte[] der = Base64.getMimeDecoder().decode(matcher.group(1));
        try {
            return KeyFactory.getInstance("RSA").generatePrivate(new PKCS8EncodedKeySpec(der));
        } catch (Exception e) {
            throw new IllegalStateException("Kan de private key niet parsen (verwacht PKCS#8 / 'BEGIN PRIVATE KEY').", e);
        }
    }

    /**
     * Geeft een access token uit voor (user, huishouden) — 1 per token (API.md §2.1).
     * Met {@code householdId}/{@code role} = {@code null} is het een **setup-token**
     * (alleen {@code sub}): de user heeft nog geen (of te kiezen) actief huishouden.
     */
    public String issueAccessToken(String userId, String householdId, HouseholdRole role) {
        Instant now = Instant.now();
        var builder = Jwts.builder()
                .subject(userId);
        if (householdId != null && role != null) {
            builder.claim("householdId", householdId);
            builder.claim("householdRole", role.name());
        }
        return builder
                .issuer(issuer)
                .issuedAt(Date.from(now))
                .expiration(Date.from(now.plus(accessTokenTtl)))
                .signWith(signingKey)
                .compact();
    }

    public Duration getAccessTokenTtl() {
        return accessTokenTtl;
    }

    public Duration getRefreshTokenTtl() {
        return refreshTokenTtl;
    }
}
