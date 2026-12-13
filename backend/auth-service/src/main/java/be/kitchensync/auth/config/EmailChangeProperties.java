package be.kitchensync.auth.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

import java.time.Duration;

/** Gebonden uit {@code auth.email-change.*} in application.yml (env-overwritable). */
@ConfigurationProperties(prefix = "auth.email-change")
public record EmailChangeProperties(
        Duration ttl,
        String baseUrl
) {
}
