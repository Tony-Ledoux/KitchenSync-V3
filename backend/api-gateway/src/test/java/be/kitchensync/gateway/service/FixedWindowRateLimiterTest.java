package be.kitchensync.gateway.service;

import org.junit.jupiter.api.Test;

import java.time.Duration;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Unit-test voor de fixed-window limiter: exact de ingestelde limiet wordt
 * toegestaan, daarna afgezworen met een {@code retryAfterSeconds} ≥ 1.
 * De limiet/window komen uit env (RATE_LIMIT_RPM / RATE_LIMIT_WINDOW) via
 * {@code RateLimitProperties}.
 */
class FixedWindowRateLimiterTest {

    @Test
    void allowsExactlyTheConfiguredLimitPerWindow() {
        FixedWindowRateLimiter limiter = new FixedWindowRateLimiter(3, Duration.ofMinutes(1));

        assertThat(limiter.tryAcquire("user:1").allowed()).isTrue();
        assertThat(limiter.tryAcquire("user:1").allowed()).isTrue();
        assertThat(limiter.tryAcquire("user:1").allowed()).isTrue();

        FixedWindowRateLimiter.Result denied = limiter.tryAcquire("user:1");
        assertThat(denied.allowed()).isFalse();
        assertThat(denied.retryAfterSeconds()).isGreaterThanOrEqualTo(1L);
    }

    @Test
    void windowsAreIndependentPerKey() {
        FixedWindowRateLimiter limiter = new FixedWindowRateLimiter(1, Duration.ofMinutes(1));

        assertThat(limiter.tryAcquire("user:1").allowed()).isTrue();
        assertThat(limiter.tryAcquire("user:1").allowed()).isFalse();
        // Andere user / andere IP: eigen venster.
        assertThat(limiter.tryAcquire("user:2").allowed()).isTrue();
        assertThat(limiter.tryAcquire("ip:81.2.3.4").allowed()).isTrue();
    }

    @Test
    void windowResetAllowsRequestsAgain() throws InterruptedException {
        FixedWindowRateLimiter limiter = new FixedWindowRateLimiter(1, Duration.ofMillis(60));

        assertThat(limiter.tryAcquire("user:1").allowed()).isTrue();
        assertThat(limiter.tryAcquire("user:1").allowed()).isFalse();

        Thread.sleep(90);

        assertThat(limiter.tryAcquire("user:1").allowed()).isTrue();
    }

    @Test
    void configValuesFlowThroughProperties() {
        // Env-mapping: auth.ratelimit.requests-per-window / window (RATE_LIMIT_RPM / RATE_LIMIT_WINDOW).
        var props = new be.kitchensync.gateway.config.RateLimitProperties(120, Duration.ofMinutes(1));
        FixedWindowRateLimiter limiter = new FixedWindowRateLimiter(props.requestsPerWindow(), props.window());

        for (int i = 0; i < 120; i++) {
            assertThat(limiter.tryAcquire("user:1").allowed()).isTrue();
        }
        assertThat(limiter.tryAcquire("user:1").allowed()).isFalse();
    }
}
