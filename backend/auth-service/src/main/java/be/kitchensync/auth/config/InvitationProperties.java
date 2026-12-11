package be.kitchensync.auth.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

import java.time.Duration;

/** Gebonden uit {@code auth.invitation.*} in application.yml (env-overwritable). */
@ConfigurationProperties(prefix = "auth.invitation")
public record InvitationProperties(
        Duration ttl,
        String baseUrl
) {
}
