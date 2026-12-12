package be.kitchensync.mail.service;

/**
 * Verzend-falen van de relay (API.md §9): de caller ontvangt een
 * {@code 502 SMTP_ERROR} — en beslist zelf wat dat betekent
 * (auth-service is best-effort: het domeinrequest slagt wél).
 */
public class MailSendException extends RuntimeException {

    public MailSendException(String message, Throwable cause) {
        super(message, cause);
    }
}
