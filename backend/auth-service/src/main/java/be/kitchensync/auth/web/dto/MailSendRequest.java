package be.kitchensync.auth.web.dto;

import java.util.List;

/**
 * Payload voor de mail-service (API.md §9 {@code POST /mail/send}).
 * De mail-service kent geen templates — auth-service stuurt de afgeronde
 * inhoud mee: {@code text} (altijd) + optioneel {@code html} (bijv. de
 * reset-e-mail met QR) + optionele {@code attachments}.
 * {@code html == null} → plain-text alleen.
 */
public record MailSendRequest(
        String to,
        String subject,
        String text,
        String html,
        List<Attachment> attachments) {

    /** Ondersteuning voor mails zonder bijlagen. */
    public MailSendRequest(String to, String subject, String text, String html) {
        this(to, subject, text, html, null);
    }

    /**
     * Bijlage (API.md §9, v0.1.10): {@code base64} = het bestand
     * (zonder data-URI-prefix). Met {@code contentId} → inline, te
     * refereren als {@code cid:{contentId}} in html; anders gewone
     * bijlage.
     */
    public record Attachment(
            String fileName,
            String contentType,
            String contentId,
            String base64) {
    }
}
