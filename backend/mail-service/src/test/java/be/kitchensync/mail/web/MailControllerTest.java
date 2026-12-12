package be.kitchensync.mail.web;

import jakarta.mail.Session;
import jakarta.mail.internet.MimeMessage;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.mail.javamail.JavaMailSender;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.web.client.RestTemplate;
import org.springframework.web.client.ResponseErrorHandler;

import java.util.Map;
import java.util.Properties;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * Integratie: het endpoint + het foutformaat uit API.md §1.1
 * ({@code {code, message, details}}) — 200 verzonden · 400
 * VALIDATION_ERROR · 502 SMTP_ERROR.
 */
@SpringBootTest(
        webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        // De sender wordt hier gemockt; de actuator-mail-healthcontributor
        // (Boot 4: MailHealthContributorAutoConfiguration) kan met een mock
        // geen 'beans' verzamelen en breekt de context. Uitsluiten.
        properties = "spring.autoconfigure.exclude="
                + "org.springframework.boot.mail.autoconfigure.MailHealthContributorAutoConfiguration")
class MailControllerTest {

    @LocalServerPort
    int port;

    @MockitoBean
    JavaMailSender sender;

    RestTemplate rest;

    private final Session session = Session.getInstance(new Properties());

    @BeforeEach
    void setUp() {
        org.mockito.Mockito.reset(sender);
        this.rest = new RestTemplate(
                new org.springframework.http.client.HttpComponentsClientHttpRequestFactory());
        this.rest.setErrorHandler(new org.springframework.web.client.ResponseErrorHandler() {
            @Override
            public boolean hasError(org.springframework.http.client.ClientHttpResponse response) {
                return false;
            }
        });
    }

    String url(String path) {
        return "http://localhost:" + port + path;
    }

    private HttpEntity<Map<String, Object>> json(Map<String, Object> body) {
        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.APPLICATION_JSON);
        return new HttpEntity<>(body, headers);
    }

    @Test
    void sendValidMailReturns200AndSends() {
        when(sender.createMimeMessage()).thenReturn(new MimeMessage(session));

        ResponseEntity<Void> response = rest.exchange(url("/mail/send"), HttpMethod.POST,
                json(Map.of("to", "tony@voorbeeld.be", "subject", "Hallo", "text", "Lichaam")),
                Void.class);

        assertThat(response.getStatusCode()).isEqualTo(HttpStatus.OK);
        verify(sender).send(any(MimeMessage.class));
    }

    @Test
    void missingFieldsReturn400ValidationError() {
        ResponseEntity<Map> response = rest.exchange(url("/mail/send"), HttpMethod.POST,
                json(Map.of("to", "x")), Map.class);

        assertThat(response.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(response.getBody()).isNotNull();
        assertThat(response.getBody().get("code")).isEqualTo("VALIDATION_ERROR");
        assertThat(response.getBody().get("message")).isInstanceOf(String.class);
        verify(sender, never()).send(any(MimeMessage.class));
    }

    @Test
    void invalidEmailAddressReturns400() {
        ResponseEntity<Map> response = rest.exchange(url("/mail/send"), HttpMethod.POST,
                json(Map.of("to", "niet-een-adres", "subject", "Hallo", "text", "Lichaam")),
                Map.class);

        assertThat(response.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(response.getBody()).isNotNull();
        assertThat(response.getBody().get("code")).isEqualTo("VALIDATION_ERROR");
        verify(sender, never()).send(any(MimeMessage.class));
    }

    @Test
    void invalidBase64AttachmentReturns400() {
        ResponseEntity<Map> response = rest.exchange(url("/mail/send"), HttpMethod.POST,
                json(Map.of("to", "tony@voorbeeld.be", "subject", "Hallo", "text", "Lichaam",
                        "attachments", java.util.List.of(Map.of(
                                "fileName", "logo.png",
                                "base64", "niet-base-64!!!")))),
                Map.class);

        assertThat(response.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(response.getBody()).isNotNull();
        assertThat(response.getBody().get("code")).isEqualTo("VALIDATION_ERROR");
        verify(sender, never()).send(any(MimeMessage.class));
    }

    @Test
    void smtpFailureReturns502SmtpError() {
        when(sender.createMimeMessage()).thenReturn(new MimeMessage(session));
        org.mockito.Mockito.doThrow(new RuntimeException("connect timeout"))
                .when(sender).send(any(MimeMessage.class));

        ResponseEntity<Map> response = rest.exchange(url("/mail/send"), HttpMethod.POST,
                json(Map.of("to", "tony@voorbeeld.be", "subject", "Hallo", "text", "Lichaam")),
                Map.class);

        assertThat(response.getStatusCode()).isEqualTo(HttpStatus.BAD_GATEWAY);
        assertThat(response.getBody()).isNotNull();
        assertThat(response.getBody().get("code")).isEqualTo("SMTP_ERROR");
    }
}
