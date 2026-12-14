package be.kitchensync.auth.mail;

import org.junit.jupiter.api.Test;
import org.thymeleaf.exceptions.TemplateInputException;

import java.util.HashMap;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/**
 * Template-rendering (v0.1.10): subject uit mail-templates.properties,
 * plain-text uit {@code templates/mail/{naam}.text}, html uit
 * {@code {naam}.html} (optioneel). Dekkingsdoel: de inhoud van de
 * reset- én de uitnodigingsmail blijft voorspelbaar als de templates
 * worden aangepast.
 */
class MailTemplatesTest {

    private final MailTemplates templates = new MailTemplates();

    private static Map<String, Object> resetVars(boolean metQr) {
        Map<String, Object> vars = new HashMap<>();
        vars.put("link", "http://localhost:3000/reset-password/abc123");
        vars.put("expiry", "2026-12-12T21:30:00");
        vars.put("code", "123456");
        if (metQr) {
            vars.put("qr", "data:image/png;base64,QUJD");
        }
        return vars;
    }

    private static Map<String, Object> invitationVars(String notitie, boolean metQr) {
        Map<String, Object> vars = new HashMap<>();
        vars.put("link", "http://localhost:3000/invite/tok123");
        vars.put("expiry", "2026-12-12T21:30:00");
        vars.put("code", "123456");
        vars.put("note", notitie);
        if (metQr) {
            vars.put("qr", "data:image/png;base64,QUJD");
        }
        return vars;
    }

    @Test
    void onderwerpenKomtUitPropertiesBestand() {
        MailTemplates.RenderedMail reset = templates.render("password-reset", resetVars(false));
        MailTemplates.RenderedMail invitation = templates.render("invitation", invitationVars(null, false));
        assertThat(reset.subject()).isEqualTo("Wachtwoord resetten — KitchenSync");
        assertThat(invitation.subject()).isEqualTo("Uitnodiging — KitchenSync");
    }

    @Test
    void resetMailPlainTextBevatLinkValiditeitEnCode() {
        MailTemplates.RenderedMail mail = templates.render("password-reset", resetVars(false));
        assertThat(mail.text())
                .contains("We hebben een verzoek ontvangen om je KitchenSync-wachtwoord te resetten.")
                .contains("geldig tot 2026-12-12T21:30:00")
                .contains("http://localhost:3000/reset-password/abc123")
                .contains("123456");
        assertThat(mail.html()).isNotNull(); // reset-mail heeft wél een html-body
    }

    @Test
    void resetMailHtmlBevatQrAlleenAlsQrMeegedeeldIs() {
        MailTemplates.RenderedMail metQr = templates.render("password-reset", resetVars(true));
        assertThat(metQr.html())
                .isNotNull()
                .contains("data:image/png;base64,QUJD")
                .contains("scan de QR-code")
                .contains("123456");

        MailTemplates.RenderedMail zonderQr = templates.render("password-reset", resetVars(false));
        assertThat(zonderQr.html())
                .isNotNull() // de template bestaat wél; alleen het QR-blok ontbreekt
                .doesNotContain("data:image/png;base64,QUJD")
                .doesNotContain("scan de QR-code");
    }

    @Test
    void uitnodigingZonderNotitieLaatNotitieRegelWeg() {
        MailTemplates.RenderedMail mail = templates.render("invitation", invitationVars(null, false));
        assertThat(mail.text())
                .contains("Je bent uitgenodigd om samen te koken in dit huishouden.")
                .contains("geldig tot 2026-12-12T21:30:00")
                .contains("http://localhost:3000/invite/tok123")
                .contains("123456")
                .contains("— KitchenSync")
                .doesNotContain("Persoonlijke notitie");
        assertThat(mail.html()).isNotNull(); // v0.1.17: uitnodiging heeft wél een html-body
    }

    @Test
    void uitnodigingMetNotitieToontNotitie() {
        MailTemplates.RenderedMail mail = templates.render("invitation",
                invitationVars("Komt van Tony", false));
        assertThat(mail.text()).contains("Persoonlijke notitie: Komt van Tony");
        assertThat(mail.html())
                .contains("Persoonlijke notitie:")
                .contains("Komt van Tony");
    }

    @Test
    void uitnodigingHtmlBevatQrAlleenAlsQrMeegedeeldIs() {
        MailTemplates.RenderedMail metQr = templates.render("invitation", invitationVars(null, true));
        assertThat(metQr.html())
                .isNotNull()
                .contains("data:image/png;base64,QUJD")
                .contains("scan de QR-code")
                .contains("123456");

        MailTemplates.RenderedMail zonderQr = templates.render("invitation", invitationVars(null, false));
        assertThat(zonderQr.html())
                .isNotNull() // de template bestaat wél; alleen het QR-blok ontbreekt
                .doesNotContain("data:image/png;base64,QUJD")
                .doesNotContain("scan de QR-code");
    }

    @Test
    void onbekendeTemplateFaaltMetUitlegbareFout() {
        assertThatThrownBy(() -> templates.render("geen-template", Map.of()))
                .isInstanceOf(TemplateInputException.class)
                .hasMessageContaining("geen-template");
    }
}
