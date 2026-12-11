package be.kitchensync.gateway.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

import java.util.List;

/**
 * CORS settings for the gateway (see docs/API.md §9).
 *
 * <p>Bound from {@code gateway.cors.*} in application.yml; every list can be
 * overridden with one env var, e.g.
 * {@code CORS_ALLOWED_ORIGINS=http://localhost:3000,http://192.168.1.50:8080}.
 */
@ConfigurationProperties(prefix = "gateway.cors")
public record CorsProperties(
        List<String> allowedOrigins,
        List<String> allowedMethods,
        List<String> allowedHeaders,
        List<String> exposedHeaders,
        long maxAge
) {
}
