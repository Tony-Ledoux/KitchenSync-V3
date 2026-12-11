package be.kitchensync.gateway.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

/** Gebonden uit {@code auth.jwt.*} in application.yml (env-overwritable). */
@ConfigurationProperties(prefix = "auth.jwt")
public record GatewayJwtProperties(
        String issuer,
        String publicKey,
        String publicKeyFile
) {
}
