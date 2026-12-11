package be.kitchensync.gateway.web;

import java.util.Map;

/**
 * Authorisatiefout in het foutformaat van {@code docs/API.md §1.1}
 * ({@code {code, message}}) — de gateway antwoordt zelf met dezelfde
 * code's als de auth-service (UNAUTHENTICATED, SESSION_EXPIRED, ...).
 */
public class GatewayAuthException extends RuntimeException {

    private final int status;
    private final String code;
    private final Map<String, Object> details;

    public GatewayAuthException(int status, String code, String message) {
        this(status, code, message, null);
    }

    public GatewayAuthException(int status, String code, String message, Map<String, Object> details) {
        super(message);
        this.status = status;
        this.code = code;
        this.details = details;
    }

    public int getStatus() {
        return status;
    }

    public String getCode() {
        return code;
    }

    public Map<String, Object> getDetails() {
        return details;
    }
}
