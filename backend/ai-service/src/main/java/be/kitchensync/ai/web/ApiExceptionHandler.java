package be.kitchensync.ai.web;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.MissingRequestHeaderException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;

import java.util.Map;

/**
 * Eén foutformaat voor alle endpoints (API.md §1.1):
 * {@code {code, message, details?}} — message in het Nederlands,
 * géén stacktraces naar de client.
 *
 * <p>Ontbrekende tenant-headers ({@code X-User-Id}/{@code X-Household-Id}) =
 * ongeldige sessie → {@code 401 UNAUTHENTICATED}: de gateway stuurt deze
 * headers alleen mee bij een geldige, huishoudensgebonden access token.
 */
@RestControllerAdvice
public class ApiExceptionHandler {

    private static final Logger log = LoggerFactory.getLogger(ApiExceptionHandler.class);

    public record ErrorBody(String code, String message, Map<String, Object> details) {
        public ErrorBody(String code, String message) {
            this(code, message, null);
        }
    }

    @ExceptionHandler(ApiException.class)
    public ResponseEntity<ErrorBody> handleApi(ApiException ex) {
        // NB: géén logger op het message-niveau die de key kan bevatten —
        // de ApiException-messages bevatten nooit secrets (API.md §8).
        return ResponseEntity.status(ex.getStatus())
                .body(new ErrorBody(ex.getCode(), ex.getMessage(), ex.getDetails()));
    }

    @ExceptionHandler(MissingRequestHeaderException.class)
    public ResponseEntity<ErrorBody> handleMissingHeader(MissingRequestHeaderException ex) {
        return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                .body(new ErrorBody("UNAUTHENTICATED", "Geen geldige sessie. Log opnieuw in."));
    }

    @ExceptionHandler(Exception.class)
    public ResponseEntity<ErrorBody> handleUnexpected(Exception ex) {
        // Geén stacktrace naar de client (API.md §1.1: 500 INTERNAL).
        // De key mag in géén log- of foutmelding verschijnen (API.md §8):
        // alleen type + message van de oorspronkelijke exceptie, en die
        // bevatten geen secrets (de LlmClient sluit die uit).
        log.error("Onverwachte fout", ex);
        return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                .body(new ErrorBody("INTERNAL", "Er ging iets onverwachts mis. Probeer het later opnieuw."));
    }
}
