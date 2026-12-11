package be.kitchensync.auth.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

import java.util.List;

/**
 * Base-URL's van de zusterservices voor de cascade-delete bij
 * {@code DELETE /auth/households/{id}} (API.md §3): per service roept auth-service
 * intern {@code DELETE {base-url}/internal/households/{id}} aan. Leeg = nog geen
 * cascade (de zusterservices hebben die endpoint nog niet).
 */
@ConfigurationProperties(prefix = "kitchensync.cascade")
public record CascadeProperties(List<String> baseUrls) {

    public CascadeProperties {
        baseUrls = baseUrls == null ? List.of() : List.copyOf(baseUrls);
    }
}
