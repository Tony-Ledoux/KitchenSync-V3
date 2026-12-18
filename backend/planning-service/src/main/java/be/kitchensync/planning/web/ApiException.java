package be.kitchensync.planning.web;

import java.util.Map;

/**
 * Domeinfout met exact het foutformaat uit {@code docs/API.md §1.1}
 * ({@code {code, message, details}}) — geen ad-hoc JSON.
 */
public class ApiException extends RuntimeException {

    private final int status;
    private final String code;
    private final Map<String, Object> details;

    public ApiException(int status, String code, String message) {
        this(status, code, message, null);
    }

    public ApiException(int status, String code, String message, Map<String, Object> details) {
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
