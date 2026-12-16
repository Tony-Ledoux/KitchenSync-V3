package be.kitchensync.auth.service;

import be.kitchensync.auth.util.QrPng;
import be.kitchensync.auth.web.dto.MailSendRequest;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;

import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.Base64;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Gedeelde opbouw van de auth-flow-e-mails (wachtwoord-reset, uitnodiging,
 * e-mail-wijziging): logo-kop (inline, {@code cid:logo} in de template),
 * optionele QR-code van de link (data-URI in de html én gewone bijlage),
 * en de template-variabelen {@code link}/{@code expiry}/{@code code}/
 * {@code note}. Vóór deze klasse was dit blok 3× letterlijk gedupliceerd
 * in de drie flow-services (SRP: opbouw uit de orkestratie gehaald).
 *
 * <p>Best-effort gedrag blijft bij {@link MailClient}: een storing in de
 * mailstraal (QR-fout, logo-missing, relay onbereikbaar) laat het
 * onderliggende request niet mislukken.
 */
@Component
public class AuthMailComposer {

    private static final Logger log = LoggerFactory.getLogger(AuthMailComposer.class);

    /** Logo voor de e-mailkop (inline, cid:logo in de template). */
    private static final String LOGO_RESOURCE = "static/images/logo.png";

    private final MailClient mailClient;

    public AuthMailComposer(MailClient mailClient) {
        this.mailClient = mailClient;
    }

    /**
     * Samenvoegen én versturen (best-effort) van een flow-e-mail.
     *
     * @param to      ontvanger (reeds genormaliseerd)
     * @param template template-naam ({@code password-reset}, {@code invitation},
     *                 {@code email-change})
     * @param link    de dieplink (reset/uitnodiging/verificatie)
     * @param expiry  reeds geformatteerde vervaldatum (ISO, lokale zone)
     * @param code    6-cijferige code
     * @param note    optionele notitie ({@code null} = afwezig, alleen uitnodiging)
     * @param withQr  QR-code van de link meenemen (niet voor e-mail-wijziging)
     */
    public void send(String to, String template, String link, String expiry,
                     String code, String note, boolean withQr) {
        Map<String, Object> vars = new HashMap<>();
        vars.put("link", link);
        vars.put("expiry", expiry);
        vars.put("code", code);
        if (note != null && !note.isBlank()) {
            vars.put("note", note);
        }

        List<MailSendRequest.Attachment> attachments = new ArrayList<>();
        // Logo: inline-bijlage met contentId 'logo'. Ontbreekt het bestand,
        // dan laat de template de kop eruit (th:if="${logo != null}").
        String logoB64 = logoBase64();
        if (logoB64 != null) {
            attachments.add(new MailSendRequest.Attachment(
                    "logo.png", "image/png", "logo", logoB64));
            vars.put("logo", "cid:logo");
        }
        // QR-code: content = dezelfde link. In de html-body als data-URI én
        // als <b>gewone bijlage</b> (qr.png, géén contentId): sommige
        // providers (o.a. Google) strippen ingebedde data-URI's — dan heeft
        // de ontvanger nog steeds een scaneerbare QR. Een generatiefout
        // laat de e-mail niet mislukken (best-effort): dan ontbreekt de QR.
        if (withQr) {
            String qrB64 = null;
            try {
                qrB64 = QrPng.toPngBase64(link);
            } catch (Exception e) {
                log.warn("QR-code voor e-mail naar {} kon niet gegenereerd worden: {}",
                        to, e.getMessage());
            }
            if (qrB64 != null) {
                attachments.add(new MailSendRequest.Attachment(
                        "qr.png", "image/png", null, qrB64));
                vars.put("qr", "data:image/png;base64," + qrB64);
            }
        }

        mailClient.sendTemplate(to, template, vars,
                attachments.isEmpty() ? null : attachments);
    }

    /**
     * Base64 van het mail-logo (classpath {@value #LOGO_RESOURCE});
     * {@code null} als het ontbreekt of niet leesbaar is — de e-mail gaat
     * dan gewoon zonder logo-kop de deur uit (best-effort, zoals de QR).
     */
    private static String logoBase64() {
        try (InputStream in = AuthMailComposer.class
                .getClassLoader().getResourceAsStream(LOGO_RESOURCE)) {
            return in == null ? null : Base64.getEncoder().encodeToString(in.readAllBytes());
        } catch (IOException e) {
            log.warn("Logo {} kon niet gelezen worden: {}", LOGO_RESOURCE, e.getMessage());
            return null;
        }
    }
}
