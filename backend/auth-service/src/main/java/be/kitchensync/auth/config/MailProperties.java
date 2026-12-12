package be.kitchensync.auth.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

/**
 * Base-URL van de mail-service (API.md §9, dunne SMTP-relay) die auth-service
 * voor alle e-mail gebruikt. Dev-default lokaal (8087); in de stack
 * {@code http://mail-service:8087}. De relay is <b>alleen intern</b>
 * bereikbaar (kitchensync-netwerk) — de gateway routeert {@code /mail} niet.
 */
@ConfigurationProperties(prefix = "kitchensync.mail")
public record MailProperties(String baseUrl) {

    public MailProperties {
        baseUrl = baseUrl == null || baseUrl.isBlank() ? "http://localhost:8087" : baseUrl;
    }
}
