package be.kitchensync.stock.web;

import jakarta.validation.ConstraintViolationException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.MissingRequestHeaderException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Eén foutformaat voor alle endpoints (API.md §1.1):
 * {@code {code, message, details?}} — message in het Nederlands,
 * géén stacktraces naar de client.
 *
 * <p>Ontbrekende tenant-headers ({@code X-User-Id}/{@code X-Household-Id}) =
 * ongeldige sessie → {@code 401 UNAUTHENTICATED}: de gateway stuurt deze
 * headers alleen mee bij een geldige, huishoudensgebonden access token, dus
 * afwezig betekent "niet (meer) geauthenticeerd".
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
        return ResponseEntity.status(ex.getStatus())
                .body(new ErrorBody(ex.getCode(), ex.getMessage(), ex.getDetails()));
    }

    /**
     * Race-afvanger (v0.1.19): twee tegelijk dezelfde (naam + fysieke locatie)
     * aanmaken — de DB-unique-constraint vangen we af als nette
     * {@code 409 CONFLICT} in plaats van een {@code 500}.
     */
    @ExceptionHandler(DataIntegrityViolationException.class)
    public ResponseEntity<ErrorBody> handleDataIntegrity(DataIntegrityViolationException ex) {
        log.warn("Unique-constraint overtreden: {}", ex.getMostSpecificCause().getMessage());
        return ResponseEntity.status(HttpStatus.CONFLICT)
                .body(new ErrorBody("CONFLICT",
                        "Er staat al een locatie met die naam in die ruimte. "
                                + "Geef het toestel een andere naam of kies een andere ruimte."));
    }

    @ExceptionHandler(MissingRequestHeaderException.class)
    public ResponseEntity<ErrorBody> handleMissingHeader(MissingRequestHeaderException ex) {
        return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                .body(new ErrorBody("UNAUTHENTICATED",
                        "Geen geldige sessie. Log opnieuw in."));
    }

    @ExceptionHandler(MethodArgumentNotValidException.class)
    public ResponseEntity<ErrorBody> handleValidation(MethodArgumentNotValidException ex) {
        Map<String, Object> details = new LinkedHashMap<>();
        ex.getBindingResult().getFieldErrors()
                .forEach(fe -> details.put(fe.getField(), List.of(fe.getDefaultMessage())));
        return ResponseEntity.badRequest()
                .body(new ErrorBody("VALIDATION_ERROR", "De invoer is onvolledig of ongeldig.", details));
    }

    @ExceptionHandler(ConstraintViolationException.class)
    public ResponseEntity<ErrorBody> handleConstraint(ConstraintViolationException ex) {
        Map<String, Object> details = new LinkedHashMap<>();
        ex.getConstraintViolations()
                .forEach(v -> details.put(String.valueOf(v.getPropertyPath()),
                        List.of(v.getMessage())));
        return ResponseEntity.badRequest()
                .body(new ErrorBody("VALIDATION_ERROR", "De invoer is onvolledig of ongeldig.", details));
    }

    @ExceptionHandler(Exception.class)
    public ResponseEntity<ErrorBody> handleUnexpected(Exception ex) {
        // Geén stacktrace naar de client (API.md §1.1: 500 INTERNAL).
        log.error("Onverwachte fout", ex);
        return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                .body(new ErrorBody("INTERNAL", "Er ging iets onverwachts mis. Probeer het later opnieuw."));
    }
}
