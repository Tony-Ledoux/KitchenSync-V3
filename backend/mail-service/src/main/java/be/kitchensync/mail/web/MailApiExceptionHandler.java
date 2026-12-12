package be.kitchensync.mail.web;

import be.kitchensync.mail.service.MailSendException;
import jakarta.validation.ConstraintViolationException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * Eén foutformaat voor alle endpoints (API.md §1.1):
 * {@code {code, message, details?}} — message in het Nederlands,
 * géén stacktraces naar de client.
 */
@RestControllerAdvice
public class MailApiExceptionHandler {

    private static final Logger log = LoggerFactory.getLogger(MailApiExceptionHandler.class);

    public record ErrorBody(String code, String message, Map<String, Object> details) {
        public ErrorBody(String code, String message) {
            this(code, message, null);
        }
    }

    @ExceptionHandler(MailSendException.class)
    public ResponseEntity<ErrorBody> handleSendFailure(MailSendException ex) {
        // SMTP-relay is buiten het bereik of geweigerd (API.md §1.1: 502).
        return ResponseEntity.status(HttpStatus.BAD_GATEWAY)
                .body(new ErrorBody("SMTP_ERROR",
                        "Het e-mailbericht kon niet verzonden worden. Probeer het later opnieuw."));
    }

    @ExceptionHandler(MethodArgumentNotValidException.class)
    public ResponseEntity<ErrorBody> handleValidation(MethodArgumentNotValidException ex) {
        Map<String, Object> details = new LinkedHashMap<>();
        ex.getBindingResult().getFieldErrors()
                .forEach(fe -> details.put(fe.getField(), java.util.List.of(fe.getDefaultMessage())));
        return ResponseEntity.badRequest()
                .body(new ErrorBody("VALIDATION_ERROR", "De invoer is onvolledig of ongeldig.", details));
    }

    @ExceptionHandler(ConstraintViolationException.class)
    public ResponseEntity<ErrorBody> handleConstraint(ConstraintViolationException ex) {
        Map<String, Object> details = new LinkedHashMap<>();
        ex.getConstraintViolations()
                .forEach(v -> details.put(String.valueOf(v.getPropertyPath()),
                        java.util.List.of(v.getMessage())));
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
