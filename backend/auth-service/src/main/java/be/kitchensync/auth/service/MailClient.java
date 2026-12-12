package be.kitchensync.auth.service;

import be.kitchensync.auth.config.MailProperties;
import be.kitchensync.auth.mail.MailTemplates;
import be.kitchensync.auth.web.dto.MailSendRequest;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;

import java.util.List;
import java.util.Map;

/**
 * E-mail via de mail-service (API.md §9, dunne SMTP-relay):
 * {@code POST {base-url}/mail/send} met de afgeronde inhoud
 * ({@code to, subject, text, html?}). De relay kent geen templates of
 * domeinkennis — de callende service rendert de inhoud zelf uit
 * templates (zie {@link MailTemplates}, v0.1.10).
 *
 * <p>Best-effort (zelfde regel als vóór de relay): een niet-bereikbare
 * relay, een SMTP-fout óf een rendert-storing mag de caller <b>niet</b>
 * laten mislukken — een wachtwoord-reset of uitnodiging is al vastgelegd
 * en de gebruiker kan "opnieuw aanvragen". Falen wordt gelogd en
 * verzwegen (zie ook {@link HouseholdCascadeClient}).
 */
@Component
public class MailClient {

    private static final Logger log = LoggerFactory.getLogger(MailClient.class);

    private final String baseUrl;
    private final MailTemplates templates;
    private final RestClient rest = RestClient.create();

    public MailClient(MailProperties properties, MailTemplates templates) {
        this.baseUrl = properties.baseUrl();
        this.templates = templates;
    }

    /**
     * Verstuur een e-mail uit een template (v0.1.10): {@code template} =
     * naam van het mailtype (bv. {@code "password-reset"} →
     * {@code templates/mail/password-reset.text}/.html + het subject uit
     * {@code mail-templates.properties}), {@code vars} = de
     * Thymeleaf-variabelen, {@code attachments} = bijlagen (inline
     * met {@code contentId} → {@code cid:...} in html). Rendert- én
     * relay-falen is best-effort (gelogd, niet gegooid), zodat een
     * storing in de mailstraal het onderliggende request (reset-aanvraag,
     * uitnodiging) niet laat mislukken.
     */
    public void sendTemplate(String to, String template, Map<String, Object> vars,
                             List<MailSendRequest.Attachment> attachments) {
        try {
            MailTemplates.RenderedMail mail = templates.render(template, vars);
            send(to, mail.subject(), mail.text(), mail.html(),
                    attachments == null || attachments.isEmpty() ? null : attachments);
        } catch (Exception e) {
            log.warn("E-mail '{}' naar {} kon niet verzonden worden: {}",
                    template, to, e.getMessage());
        }
    }

    /**
     * Verstuur de e-mail via de relay met afgeronde inhoud. {@code html} =
     * {@code null} → plain-text alleen; anders {@code multipart/alternative}.
     * {@code attachments} optioneel (v0.1.10). Fouten (niet-reikbaar, SMTP)
     * worden gelogd, niet gegooid.
     */
    public void send(String to, String subject, String text, String html,
                     List<MailSendRequest.Attachment> attachments) {
        try {
            rest.post()
                    .uri(baseUrl + "/mail/send")
                    .body(new MailSendRequest(to, subject, text, html, attachments))
                    .retrieve()
                    .toBodilessEntity();
        } catch (Exception e) {
            log.warn("E-mail naar {} (onderwerp '{}') kon niet via de mail-service "
                    + "verzonden worden: {}", to, subject, e.getMessage());
        }
    }
}
