package be.kitchensync.mail.service;

import be.kitchensync.mail.web.dto.SendMailRequest;
import jakarta.mail.Session;
import jakarta.mail.internet.MimeMessage;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.mail.javamail.JavaMailSender;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Properties;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * Unit: de relay bouwt het MIME-bericht correct af en wrappt SMTP-falen
 * in {@link MailSendException} (→ 502 SMTP_ERROR aan de caller).
 *
 * <p>De MIME-structuur wordt gecheckt op de <b>geserialiseerde wire
 * format</b> (wat SMTP écht verstuurt), niet via {@code isMimeType()}:
 * dat laadt op een lege test-{@code Session} niet betrouwbaar terug.
 * Het contract is: {@code html} afwezig → {@code text/plain};
 * {@code html} aanwezig → {@code multipart/alternative} (plain + html).
 */
@ExtendWith(MockitoExtension.class)
class MailRelayServiceTest {

    @Mock
    JavaMailSender sender;

    @InjectMocks
    MailRelayService relay;

    private Session session;

    @BeforeEach
    void setUp() {
        this.session = Session.getInstance(new Properties());
    }

    private String wire(MimeMessage message) {
        try {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            message.writeTo(out);
            return out.toString(StandardCharsets.UTF_8);
        } catch (Exception e) {
            throw new IllegalStateException("kan bericht niet serialiseren", e);
        }
    }

    @Test
    void plainTextOnlyMessageIsTextPlainOnTheWire() {
        when(sender.createMimeMessage()).thenReturn(new MimeMessage(session));

        relay.send(new SendMailRequest("tony@voorbeeld.be", "Hallo", "Lichaam", null));

        ArgumentCaptor<MimeMessage> captor = ArgumentCaptor.forClass(MimeMessage.class);
        verify(sender).send(captor.capture());
        String wire = wire(captor.getValue());

        assertThat(wire).contains("Content-Type: text/plain");
        assertThat(wire).contains("Hallo");
        assertThat(wire).contains("tony@voorbeeld.be");
        assertThat(wire).contains("Lichaam");
        assertThat(wire).doesNotContain("text/html");
    }

    @Test
    void htmlMakesMultipartAlternativeWithPlainAndHtml() {
        when(sender.createMimeMessage()).thenReturn(new MimeMessage(session));

        relay.send(new SendMailRequest("tony@voorbeeld.be", "Hallo", "Lichaam",
                "<p>Lichaam</p>"));

        ArgumentCaptor<MimeMessage> captor = ArgumentCaptor.forClass(MimeMessage.class);
        verify(sender).send(captor.capture());
        String wire = wire(captor.getValue());

        assertThat(wire).contains("Content-Type: multipart/alternative");
        assertThat(wire).contains("Content-Type: text/plain");
        assertThat(wire).contains("Content-Type: text/html");
        assertThat(wire).contains("Lichaam");
        assertThat(wire).contains("<p>Lichaam</p>");
    }

    @Test
    void smtpFailureIsWrappedInMailSendException() {
        when(sender.createMimeMessage()).thenReturn(new MimeMessage(session));
        doThrow(new RuntimeException("connect timeout"))
                .when(sender).send(any(MimeMessage.class));

        assertThatThrownBy(() ->
                relay.send(new SendMailRequest("tony@voorbeeld.be", "Hallo", "Lichaam", null)))
                .isInstanceOf(MailSendException.class)
                .hasMessageContaining("tony@voorbeeld.be");
    }

    // ── Bijlagen (v0.1.10) ──────────────────────────────────────────────

    /** 1×1 transparant PNG. */
    private static final String PNG_BASE64 =
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==";

    @Test
    void inlineAttachmentIsMultipartMixedWithContentId() {
        when(sender.createMimeMessage()).thenReturn(new MimeMessage(session));

        relay.send(new SendMailRequest("tony@voorbeeld.be", "Hallo", "Lichaam",
                "<p>Logo: <img src=\"cid:logo\"/></p>",
                java.util.List.of(new SendMailRequest.Attachment(
                        "logo.png", null, "logo", PNG_BASE64))));

        ArgumentCaptor<MimeMessage> captor = ArgumentCaptor.forClass(MimeMessage.class);
        verify(sender).send(captor.capture());
        String wire = wire(captor.getValue());

        assertThat(wire).contains("Content-Type: multipart/mixed");
        assertThat(wire).contains("Content-Type: multipart/alternative"); // lichaam blijft plain+html
        assertThat(wire).contains("Content-ID: <logo>");
        assertThat(wire).contains("Content-Disposition: inline");
        assertThat(wire).contains("logo.png");
        assertThat(wire).contains("image/png"); // content-type uit extensie geraden
    }

    @Test
    void attachmentWithoutContentIdIsDispositionAttachment() {
        when(sender.createMimeMessage()).thenReturn(new MimeMessage(session));

        relay.send(new SendMailRequest("tony@voorbeeld.be", "Hallo", "Lichaam", null,
                java.util.List.of(new SendMailRequest.Attachment(
                        "overzicht.pdf", null, null, "AAECAwQ="))));

        ArgumentCaptor<MimeMessage> captor = ArgumentCaptor.forClass(MimeMessage.class);
        verify(sender).send(captor.capture());
        String wire = wire(captor.getValue());

        assertThat(wire).contains("Content-Type: multipart/mixed");
        assertThat(wire).contains("Content-Disposition: attachment");
        assertThat(wire).contains("overzicht.pdf");
        assertThat(wire).contains("application/pdf"); // extensie-geraden
        assertThat(wire).doesNotContain("Content-ID");
    }

    @Test
    void plainTextWithAttachmentIsMixedWithoutAlternative() {
        when(sender.createMimeMessage()).thenReturn(new MimeMessage(session));

        relay.send(new SendMailRequest("tony@voorbeeld.be", "Hallo", "Lichaam", null,
                java.util.List.of(new SendMailRequest.Attachment(
                        "afbeelding.png", "image/png", null, PNG_BASE64))));

        ArgumentCaptor<MimeMessage> captor = ArgumentCaptor.forClass(MimeMessage.class);
        verify(sender).send(captor.capture());
        String wire = wire(captor.getValue());

        assertThat(wire).contains("Content-Type: multipart/mixed");
        assertThat(wire).doesNotContain("multipart/alternative"); // géén html → geen alternatief
        assertThat(wire).contains("Content-Type: text/plain");
    }
}
