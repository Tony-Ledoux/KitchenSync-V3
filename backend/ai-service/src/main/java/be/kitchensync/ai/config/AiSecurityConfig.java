package be.kitchensync.ai.config;

import be.kitchensync.ai.security.AiKeyCipher;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/**
 * Master-key voor de per-huishouden API-keys (API.md §8 v0.1.21):
 * {@code ai.encryption-key} (env {@code AI_ENCRYPTION_KEY}, 64 hex chars).
 * Fail-fast bij een ongeldige key: liever de service niet starten dan
 * still-silent encryptie/decryptie-fouten geven.
 */
@Configuration
public class AiSecurityConfig {

    @Bean
    public AiKeyCipher aiKeyCipher(@Value("${ai.encryption-key}") String encryptionKey) {
        return new AiKeyCipher(encryptionKey);
    }
}
