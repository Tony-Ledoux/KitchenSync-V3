package be.kitchensync.mail.web.dto;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;

import java.util.List;

/**
 * Inhoud van een e-mail (API.md §9). De caller maakt de tekst/HTML
 * zelf af — de relay kent geen templates. {@code html} optioneel:
 * afwezig → plain-text alleen; aanwezig → {@code multipart/alternative}.
 *
 * <p>{@code attachments} (v0.1.10) optioneel: een lijst met
 * {@link Attachment}. Met een {@code contentId} wordt het bestand
 * <b>inline</b> meegegeven ({@code Content-Disposition: inline} +
 * {@code Content-ID}) zodat html het kan refereren als {@code cid:logo};
 * anders als gewone bijlage.
 */
public record SendMailRequest(
        @NotBlank @Email String to,
        @NotBlank String subject,
        @NotBlank String text,
        String html,
        List<@Valid Attachment> attachments) {

    /** Ondersteuning voor callers die géén bijlagen hebben. */
    public SendMailRequest(String to, String subject, String text, String html) {
        this(to, subject, text, html, null);
    }

    /**
     * Eén bijlage (v0.1.10): {@code base64} = het bestand in base64
     * (zonder data-URI-prefix), {@code fileName} de naam in de mail,
     * {@code contentId} optioneel (inline, te refereren als
     * {@code cid:{contentId}} in html), {@code contentType} optioneel
     * (anders geraden uit de extensie van {@code fileName}).
     */
    public record Attachment(
            @NotBlank String fileName,
            String contentType,
            String contentId,
            @NotBlank @Base64Encoded String base64) {
    }
}
