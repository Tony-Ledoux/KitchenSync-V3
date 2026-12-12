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

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Dunne SMTP-relay (API.md §9): de caller stuurt de <b>afgemaakte</b>
 * inhoud mee ({@code text} + optioneel {@code html}); deze service bouwt
 * daar een MIME-bericht van en versturen het synchroon via SMTP. Geen
 * templates, geen domeinkennis — elke service kan zó mailen, zonder eigen
 * SMTP-config.
 *
 * <p>De MIME-structuur wordt rechtstreeks met {@code jakarta.mail}
 * opgebouwd (stabiele API) i.p.v. {@code MimeMessageHelper}, omdat het
 * gedrag van die laatste in Spring 7 is veranderd (geneste
 * multiparten). Het contract is eenvoudig:
 * <ul>
 *   <li>{@code html} afwezig → {@code text/plain}</li>
 *   <li>{@code html} aanwezig → {@code multipart/alternative}
 *       (plain + html, in die volgorde)</li>
 * </ul>
 */
@Service
public class MailRelayService {

    private static final Logger log = LoggerFactory.getLogger(MailRelayService.class);
    private static final String CHARSET = "UTF-8";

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
            if (request.html() != null) {
                message.setContent(alternative(request.text(), request.html()));
            } else {
                message.setText(request.text(), CHARSET);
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
}
