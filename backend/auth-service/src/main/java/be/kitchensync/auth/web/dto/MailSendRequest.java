package be.kitchensync.auth.web.dto;

/**
 * Payload voor de mail-service (API.md §9 {@code POST /mail/send}).
 * De mail-service kent geen templates — auth-service stuurt de afgeronde
 * inhoud mee: {@code text} (altijd) + optioneel {@code html} (bijv. de
 * reset-e-mail met QR). {@code html == null} → plain-text alleen.
 */
public record MailSendRequest(
        String to,
        String subject,
        String text,
        String html) {
}
