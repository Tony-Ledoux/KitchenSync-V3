package be.kitchensync.mail.service;

import be.kitchensync.mail.web.dto.SendMailRequest;
import jakarta.mail.Message;
import jakarta.mail.MessagingException;
import jakarta.mail.internet.InternetAddress;
import jakarta.mail.internet.MimeBodyPart;
import jakarta.mail.internet.MimeMessage;
import jakarta.mail.internet.MimeMultipart;
import org.springframework.mail.javamail.JavaMailSender;
import org.springframework.stereotype.Service;

import java.util.Base64;
import java.util.List;
import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Dunne SMTP-relay (API.md §9): de caller stuurt de <b>afgemaakte</b>
 * inhoud mee ({@code text} + optioneel {@code html} + optionele
 * {@code attachments}, v0.1.10); deze service bouwt daar een
 * MIME-bericht van en versturen het synchroon via SMTP. Geen
 * templates, geen domeinkennis — elke service kan zó mailen, zonder
 * eigen SMTP-config.
 *
 * <p>De MIME-structuur wordt rechtstreeks met {@code jakarta.mail}
 * opgebouwd (stabiele API) i.p.v. {@code MimeMessageHelper}, omdat het
 * gedrag van die laatste in Spring 7 is veranderd (geneste
 * multiparten). Het contract is:
 * <ul>
 *   <li>{@code html} afwezig én géén bijlagen → {@code text/plain}</li>
 *   <li>{@code html} aanwezig, géén bijlagen → {@code multipart/alternative}
 *       (plain + html, in die volgorde)</li>
 *   <li>bijlagen → {@code multipart/mixed}: het lichaam (plain, of
 *       alternative) als eerste part, daarna de bijlagen —
 *       met {@code contentId} als <b>inline</b> part (te refereren als
 *       {@code cid:...} in html), anders {@code attachment}</li>
 * </ul>
 */
@Service
public class MailRelayService {

    private static final Logger log = LoggerFactory.getLogger(MailRelayService.class);
    private static final String CHARSET = "UTF-8";

    /** Content-types voor veelgebruikte bijlagen; ontbreekt er geen
     *  expliciete {@code contentType} bij, dan valt het hier op terug. */
    private static final Map<String, String> CONTENT_TYPES_BY_EXTENSION = Map.ofEntries(
            Map.entry("png", "image/png"),
            Map.entry("jpg", "image/jpeg"),
            Map.entry("jpeg", "image/jpeg"),
            Map.entry("gif", "image/gif"),
            Map.entry("svg", "image/svg+xml"),
            Map.entry("webp", "image/webp"),
            Map.entry("pdf", "application/pdf"),
            Map.entry("txt", "text/plain"),
            Map.entry("csv", "text/csv"),
            Map.entry("json", "application/json"));

    private final JavaMailSender mailSender;

    public MailRelayService(JavaMailSender mailSender) {
        this.mailSender = mailSender;
    }

    /**
     * Verstuur het bericht.
     *
     * @throws MailSendException bij een SMTP-/constructiefout (→ 502)
     */
    public void send(SendMailRequest request) {
        try {
            MimeMessage message = mailSender.createMimeMessage();
            message.setSubject(request.subject(), CHARSET);
            message.addRecipient(Message.RecipientType.TO, new InternetAddress(request.to()));

            boolean hasAttachments = request.attachments() != null && !request.attachments().isEmpty();
            if (!hasAttachments) {
                if (request.html() != null) {
                    message.setContent(alternative(request.text(), request.html()));
                } else {
                    message.setText(request.text(), CHARSET);
                }
            } else {
                message.setContent(withAttachments(request));
            }
            mailSender.send(message);
        } catch (MessagingException e) {
            throw new MailSendException(
                    "E-mail naar " + request.to() + " kon niet worden opgebouwd.", e);
        } catch (Exception e) {
            log.error("E-mail naar {} onderwerp '{}' kon niet verzonden worden (SMTP): {}",
                    request.to(), request.subject(), e.getMessage(), e);
            throw new MailSendException(
                    "E-mail naar " + request.to() + " kon niet verzonden worden.", e);
        }
    }

    /** {@code multipart/alternative} met een plain- én een html-part. */
    private MimeMultipart alternative(String text, String html) throws MessagingException {
        MimeMultipart multipart = new MimeMultipart("alternative");
        MimeBodyPart plain = new MimeBodyPart();
        plain.setText(text, CHARSET);
        MimeBodyPart htmlPart = new MimeBodyPart();
        htmlPart.setContent(html, "text/html;charset=" + CHARSET);
        multipart.addBodyPart(plain);
        multipart.addBodyPart(htmlPart);
        return multipart;
    }

    /**
     * {@code multipart/mixed}: het tekst-/html-lichaam als eerste part,
     * daarna de bijlagen (v0.1.10). Inline-bijlagen ({@code contentId})
     * zijn {@code Content-Disposition: inline} + {@code Content-ID},
     * te refereren in html als {@code cid:{contentId}}; de rest is
     * {@code attachment}.
     */
    private MimeMultipart withAttachments(SendMailRequest request) throws MessagingException {
        MimeMultipart mixed = new MimeMultipart("mixed");

        MimeBodyPart body = new MimeBodyPart();
        if (request.html() != null) {
            // Het html-lichaam (plain+html) wordt één part van de mixed.
            body.setContent(alternative(request.text(), request.html()));
        } else {
            body.setText(request.text(), CHARSET);
        }
        mixed.addBodyPart(body);

        for (SendMailRequest.Attachment attachment : request.attachments()) {
            byte[] bytes = Base64.getDecoder().decode(attachment.base64());
            MimeBodyPart part = new MimeBodyPart();
            part.setFileName(attachment.fileName());
            part.setContent(bytes, contentType(attachment));
            if (attachment.contentId() != null && !attachment.contentId().isBlank()) {
                // Inline: html kan het refereren als cid:{contentId}.
                part.setHeader("Content-ID", "<" + attachment.contentId() + ">");
                part.setDisposition("inline");
            } else {
                part.setDisposition("attachment");
            }
            mixed.addBodyPart(part);
        }
        return mixed;
    }

    /** Content-type van de bijlage: expliciet, of geraden uit de extensie. */
    private static String contentType(SendMailRequest.Attachment attachment) {
        if (attachment.contentType() != null && !attachment.contentType().isBlank()) {
            return attachment.contentType().trim();
        }
        String name = attachment.fileName() == null ? "" : attachment.fileName().toLowerCase();
        int dot = name.lastIndexOf('.');
        if (dot >= 0 && dot < name.length() - 1) {
            return CONTENT_TYPES_BY_EXTENSION.getOrDefault(name.substring(dot + 1), "application/octet-stream");
        }
        return "application/octet-stream";
    }
}
