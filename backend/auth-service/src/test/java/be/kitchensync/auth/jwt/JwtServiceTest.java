package be.kitchensync.auth.jwt;

import be.kitchensync.auth.domain.HouseholdRole;
import io.jsonwebtoken.Claims;
import io.jsonwebtoken.Jwts;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.interfaces.RSAPrivateKey;
import java.security.interfaces.RSAPublicKey;
import java.time.Duration;
import java.util.Base64;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/**
 * Unit: de access-token claims (sub, householdId, householdRole, iss, exp)
 * zijn exact zoals API.md §2.1, en de gateway (publieke key) kan verifiëren.
 */
class JwtServiceTest {

    static KeyPair keyPair;
    static String privatePem;
    static JwtService jwt;

    @BeforeAll
    static void setUp() throws Exception {
        KeyPairGenerator generator = KeyPairGenerator.getInstance("RSA");
        generator.initialize(2048);
        keyPair = generator.generateKeyPair();
        privatePem = toPem("PRIVATE KEY", ((RSAPrivateKey) keyPair.getPrivate()).getEncoded());
        jwt = new JwtService("kitchensync", Duration.ofMinutes(15), Duration.ofDays(7),
                privatePem, null);
    }

    @Test
    void issuedTokenHasContractClaimsAndVerifiesWithPublicKey() {
        java.time.Instant before = java.time.Instant.now();
        String token = jwt.issueAccessToken("user-1", "house-1", HouseholdRole.OWNER);
        java.time.Instant after = java.time.Instant.now();

        Claims claims = Jwts.parser()
                .verifyWith((RSAPublicKey) keyPair.getPublic())
                .requireIssuer("kitchensync")
                .build()
                .parseSignedClaims(token)
                .getPayload();

        assertThat(claims.getSubject()).isEqualTo("user-1");
        assertThat(claims.get("householdId", String.class)).isEqualTo("house-1");
        assertThat(claims.get("householdRole", String.class)).isEqualTo("OWNER");
        // exp = issuance + 15 min (config)
        // exp is een integer-aantal seconden (JWT-norm) → afgerond naar beneden.
        assertThat(claims.getExpiration().toInstant())
                .isBetween(java.time.Instant.ofEpochSecond(before.getEpochSecond())
                        .plus(Duration.ofMinutes(15)),
                        after.plus(Duration.ofMinutes(15)));
    }

    @Test
    void setupTokenHasNoHouseholdClaims() {
        String token = jwt.issueAccessToken("user-2", null, null);
        Claims claims = Jwts.parser()
                .verifyWith((RSAPublicKey) keyPair.getPublic())
                .requireIssuer("kitchensync")
                .build()
                .parseSignedClaims(token)
                .getPayload();

        assertThat(claims.getSubject()).isEqualTo("user-2");
        assertThat(claims.get("householdId")).isNull();
        assertThat(claims.get("householdRole")).isNull();
        assertThat(claims.getExpiration()).isNotNull();
    }

    @Test
    void tamperedTokenFailsVerification() {
        String token = jwt.issueAccessToken("user-1", "house-1", HouseholdRole.MEMBER);
        String tampered = token.substring(0, token.length() - 3) + "abc";

        assertThatThrownBy(() -> Jwts.parser()
                .verifyWith((RSAPublicKey) keyPair.getPublic())
                .build()
                .parseSignedClaims(tampered))
                .isInstanceOf(io.jsonwebtoken.security.SecurityException.class);
    }

    static String toPem(String label, byte[] der) {
        String base64 = Base64.getMimeEncoder(64, "\n".getBytes()).encodeToString(der);
        return "-----BEGIN " + label + "-----\n" + base64 + "\n-----END " + label + "-----\n";
    }
}
