package be.kitchensync.gateway.service;

import java.time.Duration;
import java.util.Iterator;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * In-memory fixed-window rate-limiter (API.md §9). Bewuste keuze: geen Redis —
 * één gateway-instance in deze deploy. Instelbaar via env
 * ({@code RATE_LIMIT_RPM}, {@code RATE_LIMIT_WINDOW}).
 */
public class FixedWindowRateLimiter {

    private final int limit;
    private final long windowMillis;
    private final Map<String, Window> windows = new ConcurrentHashMap<>();

    public FixedWindowRateLimiter(int limit, Duration window) {
        this.limit = limit;
        this.windowMillis = window.toMillis();
    }

    /**
     * @return {@code allowed}, bij afwijzing {@code retryAfterSeconds}
     *         (afgerond naar minstens 1) voor de {@code Retry-After}-header,
     *         en {@code remaining} voor de {@code X-RateLimit-Remaining}-header
     *         (API.md §9; 0 bij afwijzing).
     */
    public Result tryAcquire(String key) {
        purgeIfLarge();
        long now = System.currentTimeMillis();
        Window window = windows.compute(key, (k, current) ->
                (current == null || now - current.windowStart >= windowMillis)
                        ? new Window(now)
                        : current);
        int taken = window.counter.incrementAndGet();
        if (taken <= limit) {
            long remaining = Math.max(0L, (long) limit - taken);
            return new Result(true, 0L, remaining);
        }
        long remaining = window.windowStart + windowMillis - now;
        long retryAfter = Math.max(1L, (remaining + 999) / 1000);
        return new Result(false, retryAfter, 0L);
    }

    /**
     * De key-ruimte wordt per request gemaximeerd: zodra het aantal vensters
     * groter is dan 4× de verwachte actieve clients, worden verlopen vensters
     * weggegooid (deveneer-guard tegen langlopende gateways).
     */
    private void purgeIfLarge() {
        if (windows.size() < 16_384) {
            return;
        }
        long now = System.currentTimeMillis();
        Iterator<Map.Entry<String, Window>> it = windows.entrySet().iterator();
        while (it.hasNext()) {
            if (now - it.next().getValue().windowStart >= windowMillis) {
                it.remove();
            }
        }
    }

    /** Outcome van {@link #tryAcquire}. */
    public record Result(boolean allowed, long retryAfterSeconds, long remaining) {
        public static final Result ALLOWED = new Result(true, 0, 0);

        public Result(boolean allowed) {
            this(allowed, 0);
        }

        public Result(boolean allowed, long retryAfterSeconds) {
            this(allowed, retryAfterSeconds, 0L);
        }
    }

    private static final class Window {
        private final long windowStart;
        private final AtomicInteger counter = new AtomicInteger();

        Window(long windowStart) {
            this.windowStart = windowStart;
        }
    }
}
