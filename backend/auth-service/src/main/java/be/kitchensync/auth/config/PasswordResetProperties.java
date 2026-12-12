package be.kitchensync.auth.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

import java.time.Duration;

/** Gebonden uit {@code auth.password-reset.*} in application.yml (env-overwritable). */
@ConfigurationProperties(prefix = "auth.password-reset")
public record PasswordResetProperties(
        Duration ttl,
        String baseUrl
) {
}
