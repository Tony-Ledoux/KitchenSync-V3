package be.kitchensync.auth.service;

import be.kitchensync.auth.config.MailProperties;
import be.kitchensync.auth.web.dto.MailSendRequest;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;

/**
 * E-mail via de mail-service (API.md §9, dunne SMTP-relay):
 * {@code POST {base-url}/mail/send} met de afgeronde inhoud
 * ({@code to, subject, text, html?}). De relay kent geen templates of
 * domeinkennis — de caller (auth-service) maakt de tekst/HTML zelf af.
 *
 * <p>Best-effort (zelfde regel als vóór de relay): een niet-bereikbare
 * relay of een SMTP-fout mag de caller <b>niet</b> laten mislukken — een
 * wachtwoord-reset of uitnodiging is al vastgelegd en de gebruiker kan
 * "opnieuw aanvragen". Falen wordt gelogd en verzwegen (zie ook
 * {@link HouseholdCascadeClient}).
 */
@Component
public class MailClient {

    private static final Logger log = LoggerFactory.getLogger(MailClient.class);

    private final String baseUrl;
    private final RestClient rest = RestClient.create();

    public MailClient(MailProperties properties) {
        this.baseUrl = properties.baseUrl();
    }

    /**
     * Verstuur de e-mail via de relay. {@code html} = {@code null} →
     * plain-text alleen; anders {@code multipart/alternative}.
     * Fouten (niet-reikbaar, SMTP) worden gelogd, niet gegooid.
     */
    public void send(String to, String subject, String text, String html) {
        try {
            rest.post()
                    .uri(baseUrl + "/mail/send")
                    .body(new MailSendRequest(to, subject, text, html))
                    .retrieve()
                    .toBodilessEntity();
        } catch (Exception e) {
            log.warn("E-mail naar {} (onderwerp '{}') kon niet via de mail-service "
                    + "verzonden worden: {}", to, subject, e.getMessage());
        }
    }
}
