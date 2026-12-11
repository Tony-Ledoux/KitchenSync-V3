package be.kitchensync.auth.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

import java.time.Duration;

/** Gebonden uit {@code auth.jwt.*} in application.yml (env-overwritable). */
@ConfigurationProperties(prefix = "auth.jwt")
public record AuthJwtProperties(
        String issuer,
        Duration accessTokenTtl,
        Duration refreshTokenTtl,
        String privateKey,
        String privateKeyFile
) {
}
