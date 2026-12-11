package be.kitchensync.gateway.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

import java.time.Duration;

/**
 * Rate-limiting (API.md §9): in-memory fixed window, instelbaar via env:
 * {@code RATE_LIMIT_RPM} (default 120) en {@code RATE_LIMIT_WINDOW} (default PT1M).
 */
@ConfigurationProperties(prefix = "auth.ratelimit")
public record RateLimitProperties(
        int requestsPerWindow,
        Duration window
) {
}
