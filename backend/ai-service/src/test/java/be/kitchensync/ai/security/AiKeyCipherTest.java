package be.kitchensync.ai.security;

import org.junit.jupiter.api.Test;

import java.nio.charset.StandardCharsets;
import java.util.Base64;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/**
 * Unit-tests voor de AES-256-GCM-codering van de per-huishouden
 * LLM-API-key (API.md §8, v0.1.21): de ruwe key staat nooit in de
 * opslagwaarde; een gewijzigde master-key maakt de key onleesbaar
 * (in plaats van cleartext te onthullen).
 */
class AiKeyCipherTest {

    private static final String KEY_1 =
            "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    private static final String KEY_2 =
            "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210";

    @Test
    void encryptThenDecryptRoundTrips() {
        AiKeyCipher cipher = new AiKeyCipher(KEY_1);
        String encoded = cipher.encrypt("sk-test-1234");
        assertThat(cipher.decrypt(encoded)).isEqualTo("sk-test-1234");
    }

    @Test
    void storedValueNeverContainsTheRawKey() {
        AiKeyCipher cipher = new AiKeyCipher(KEY_1);
        String secret = "sk-supergeheim-apikey-9876";
        String encoded = cipher.encrypt(secret);
        assertThat(encoded).doesNotContain(secret);
        // Opmaak: base64(iv 12 + ciphertext + GCM-tag 16)
        byte[] raw = Base64.getDecoder().decode(encoded);
        assertThat(raw).hasSizeGreaterThanOrEqualTo(12 + 16 + secret.getBytes(StandardCharsets.UTF_8).length);
    }

    @Test
    void sameKeyEncryptsToDifferentCiphertextsPerWrite() {
        // Willekeurige IV per write: twee opslagwaarden van dezelfde
        // plaintext mogen niet bit-voor-bit gelijk zijn.
        AiKeyCipher cipher = new AiKeyCipher(KEY_1);
        String secret = "sk-same-key";
        assertThat(cipher.encrypt(secret)).isNotEqualTo(cipher.encrypt(secret));
    }

    @Test
    void wrongMasterKeyMakesKeyUnreadableNotCleartext() {
        AiKeyCipher writer = new AiKeyCipher(KEY_1);
        String encoded = writer.encrypt("sk-test-1234");
        AiKeyCipher otherReader = new AiKeyCipher(KEY_2);
        assertThatThrownBy(() -> otherReader.decrypt(encoded))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("Vul de API-key opnieuw in");
    }

    @Test
    void tamperedCiphertextFailsAuthentication() {
        AiKeyCipher cipher = new AiKeyCipher(KEY_1);
        byte[] raw = Base64.getDecoder().decode(cipher.encrypt("sk-test-1234"));
        raw[raw.length / 2] ^= 0x01; // één bit flip in de ciphertext
        String tampered = Base64.getEncoder().encodeToString(raw);
        assertThatThrownBy(() -> cipher.decrypt(tampered))
                .isInstanceOf(IllegalStateException.class);
    }

    @Test
    void rejectsMasterKeyThatIsNot32Bytes() {
        assertThatThrownBy(() -> new AiKeyCipher("0123"))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("64 hex-tekens");
    }

    @Test
    void rejectsNonHexMasterKey() {
        assertThatThrownBy(() -> new AiKeyCipher(
                "0123456789abcdef0123456789abcdef0123456789abcdef0123456789xyzw"))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("hexadecimaal");
    }
}
