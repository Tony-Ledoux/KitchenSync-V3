package be.kitchensync.mail.web.dto;

import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;

/**
 * Inhoud van een e-mail (API.md §9). De caller maakt de tekst/HTML
 * zelf af — de relay kent geen templates. {@code html} optioneel:
 * afwezig → plain-text alleen; aanwezig → {@code multipart/alternative}.
 */
public record SendMailRequest(
        @NotBlank @Email String to,
        @NotBlank String subject,
        @NotBlank String text,
        String html) {
}
