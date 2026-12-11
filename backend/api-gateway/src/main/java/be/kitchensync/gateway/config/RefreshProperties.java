package be.kitchensync.gateway.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

/**
 * Intern refresh-endpoint (API.md §2.2): alleen de gateway roept dit aan,
 * nooit publiek routeerbaar.
 */
@ConfigurationProperties(prefix = "auth.refresh")
public record RefreshProperties(
        String url
) {
}
