package be.kitchensync.file.web;

import jakarta.validation.ConstraintViolationException;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.MissingRequestHeaderException;
import org.springframework.web.bind.MissingServletRequestParameterException;
import org.springframework.web.multipart.support.MissingServletRequestPartException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.multipart.MaxUploadSizeExceededException;
import org.springframework.web.bind.annotation.RestControllerAdvice;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Eén foutformaat voor alle endpoints (API.md §1.1):
 * {@code {code, message, details?}} — message in het Nederlands,
 * géén stacktraces naar de client.
 *
 * <p>Ontbrekende tenant-headers ({@code X-User-Id}) = ongeldige sessie →
 * {@code 401 UNAUTHENTICATED}: de gateway stuurt deze header alleen mee bij
 * een geldige access token, dus afwezig betekent "niet (meer) geauthenticeerd".
 * (Ontbrekende {@code X-Household-Id} op tenant-paden wordt expliciet
 * vertaald naar {@code 404} in de controller — anti-lek, API.md §2.3.)
 */
@Slf4j
@RestControllerAdvice
public class ApiExceptionHandler {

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

    @ExceptionHandler(MissingRequestHeaderException.class)
    public ResponseEntity<ErrorBody> handleMissingHeader(MissingRequestHeaderException ex) {
        return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                .body(new ErrorBody("UNAUTHENTICATED",
                        "Geen geldige sessie. Log opnieuw in."));
    }

    /** Multipart-limiet overschreden (transportniveau) = zelfde contractfout als [FileController]. */
    @ExceptionHandler(MaxUploadSizeExceededException.class)
    public ResponseEntity<ErrorBody> handleUploadTooLarge(MaxUploadSizeExceededException ex) {
        // 413 rechtstreeks: HttpStatus.PAYLOAD_TOO_LARGE is deprecated in
        // Spring 7 (constantes verhuisden naar HttpStatusCode).
        return ResponseEntity.status(413)
                .body(new ErrorBody("PAYLOAD_TOO_LARGE",
                        "Het bestand is groter dan 8 MB."));
    }

    /** Ontbrekend `file`-part in de multipart-upload. */
    @ExceptionHandler(MissingServletRequestPartException.class)
    public ResponseEntity<ErrorBody> handleMissingPart(MissingServletRequestPartException ex) {
        Map<String, Object> details = new LinkedHashMap<>();
        details.put(ex.getRequestPartName(), List.of("is verplicht."));
        return ResponseEntity.badRequest()
                .body(new ErrorBody("VALIDATION_ERROR", "De invoer is onvolledig of ongeldig.", details));
    }

    @ExceptionHandler(MissingServletRequestParameterException.class)
    public ResponseEntity<ErrorBody> handleMissingParam(MissingServletRequestParameterException ex) {
        Map<String, Object> details = new LinkedHashMap<>();
        details.put(ex.getParameterName(), List.of("is verplicht."));
        return ResponseEntity.badRequest()
                .body(new ErrorBody("VALIDATION_ERROR", "De invoer is onvolledig of ongeldig.", details));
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
