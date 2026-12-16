package be.kitchensync.auth.service;

import be.kitchensync.auth.config.PasswordResetProperties;
import be.kitchensync.auth.domain.User;
import be.kitchensync.auth.repository.PasswordResetTokenRepository;
import be.kitchensync.auth.repository.UserRepository;
import be.kitchensync.auth.web.dto.MailSendRequest;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.mockito.junit.jupiter.MockitoSettings;
import org.mockito.quality.Strictness;

import java.time.Duration;
import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyMap;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * Unit: de reset-e-mail van {@link PasswordResetService#request} wordt
 * via {@code sendTemplate} gestuurd met de juiste variabelen én de
 * juiste bijlagen (v0.1.10): het logo <b>inline</b> (contentId "logo",
 * te refereren als cid:logo in de template) en de QR-code als
 * <b>gewone bijlage</b> (qr.png, geen contentId) — de data-URI in de
 * html kan door providers gestript worden (o.a. Google), de losse
 * qr.png blijft dan nog scaneerbaar.
 */
@ExtendWith(MockitoExtension.class)
@MockitoSettings(strictness = Strictness.LENIENT)
class PasswordResetMailTest {

    @Mock
    UserRepository users;
    @Mock
    PasswordResetTokenRepository tokens;
    @Mock
    RefreshSessionService refreshSessions;
    @Mock
    MailClient mailClient;

    private AuthMailComposer composer;

    @BeforeEach
    void setUp() {
        // Echte composer (logo/QR-compositie) bovenop de gemockte relay.
        composer = new AuthMailComposer(mailClient);
    }

    @Test
    @SuppressWarnings("unchecked")
    void resetMailBevatLogoInlineEnQrAlsBijlage() {
        User user = new User("user-1", "tony@voorbeeld.be", "hash", "Tony");
        when(users.findByEmail("tony@voorbeeld.be")).thenReturn(java.util.Optional.of(user));
        when(tokens.save(any())).thenAnswer(inv -> inv.getArgument(0));

        PasswordResetService service = new PasswordResetService(users, tokens, refreshSessions,
                new PasswordResetProperties(Duration.ofHours(1), "http://localhost:3000"),
                composer);

        service.request("tony@voorbeeld.be");

        ArgumentCaptor<String> to = ArgumentCaptor.forClass(String.class);
        ArgumentCaptor<String> template = ArgumentCaptor.forClass(String.class);
        ArgumentCaptor<Map<String, Object>> vars = ArgumentCaptor.forClass(Map.class);
        ArgumentCaptor<List<MailSendRequest.Attachment>> attachments =
                ArgumentCaptor.forClass(List.class);
        verify(mailClient).sendTemplate(to.capture(), template.capture(), vars.capture(),
                attachments.capture());

        // Doel + template + kernvariabelen
        assertThat(to.getValue()).isEqualTo("tony@voorbeeld.be");
        assertThat(template.getValue()).isEqualTo("password-reset");
        Map<String, Object> v = vars.getValue();
        assertThat((String) v.get("link")).contains("http://localhost:3000/reset-password/");
        assertThat(v.get("expiry")).isNotNull();
        assertThat((String) v.get("code")).matches("\\d{6}");
        assertThat((String) v.get("qr")).startsWith("data:image/png;base64,");

        // Bijlagen: logo INLINE (contentId) + qr.png als GEWONE bijlage
        List<MailSendRequest.Attachment> atts = attachments.getValue();
        assertThat(atts).hasSize(2);

        MailSendRequest.Attachment logo = atts.stream()
                .filter(a -> "logo".equals(a.contentId()))
                .findFirst().orElseThrow();
        assertThat(logo.fileName()).isEqualTo("logo.png");
        assertThat(logo.contentType()).isEqualTo("image/png");
        assertThat(logo.base64()).isNotEmpty(); // logo.png aanwezig op de classpath
        // html refereert het als cid:logo (template th:if="${logo != null}")
        assertThat(v.get("logo")).isEqualTo("cid:logo");

        MailSendRequest.Attachment qr = atts.stream()
                .filter(a -> "qr.png".equals(a.fileName()))
                .findFirst().orElseThrow();
        assertThat(qr.contentId()).isNull(); // gewone bijlage, géén inline
        assertThat(qr.contentType()).isEqualTo("image/png");
        // zelfde afbeelding als de data-URI in de html-body
        String qrDataUri = (String) v.get("qr");
        assertThat(qr.base64()).isEqualTo(qrDataUri.substring("data:image/png;base64,".length()));
    }
}
