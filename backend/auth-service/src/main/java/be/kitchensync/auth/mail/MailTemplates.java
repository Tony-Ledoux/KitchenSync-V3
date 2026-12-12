package be.kitchensync.auth.mail;

import org.springframework.stereotype.Component;
import org.thymeleaf.TemplateEngine;
import org.thymeleaf.context.Context;
import org.thymeleaf.templatemode.TemplateMode;
import org.thymeleaf.templateresolver.ClassLoaderTemplateResolver;

import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.Reader;
import java.nio.charset.StandardCharsets;
import java.util.Locale;
import java.util.Map;
import java.util.Properties;

/**
 * E-mailinhoud uit templates (v0.1.10). De callende service rendert zelf
 * (API.md §9: de mail-service blijft een dunne SMTP-relay zonder
 * domeinkennis) — deze klasse is die render-laag.
 *
 * <p>Per mailtype, in {@code templates/mail/}:
 * <ul>
 *   <li>{@code {naam}.text} — plain-text body (altijd; het relay-contract
 *       vereist {@code text}),</li>
 *   <li>{@code {naam}.html} — optionele html-body (aanwezig → de relay
 *       stuurt {@code multipart/alternative}).</li>
 * </ul>
 * Het <b>onderwerp</b> staat in {@code mail-templates.properties}
 * ({@code mail.{naam}.subject=...}). Variabelen en conditionals via
 * Thymeleaf: {@code [[${var}]]} (inlined/natural templating) voor tekst,
 * {@code th:if}/{@code th:src} voor attributen — let op: een kaal
 * {@code ${var}} in tekst wordt géén substitutie.
 *
 * <p>Bewuste keuze: de {@code .text}-bestanden worden (zoals de
 * {@code .html}-bestanden) als <b>HTML</b> geparsed, zodat één template
 * dialect beide bestaansvormen dekt en optionele regels netjes
 * {@code <th:block th:if=...>} achter kunnen — {@code th:block} zelf
 * wordt niet geserialiseerd. Gevolgen voor de .text-templates: geen
 * rauwe {@code &} of {@code <} in de tekst (HTML-escape waar nodig), en
 * invoervariabelen worden HTML-geëscaped (beveiligd).
 *
 * <p>Statusloos en stateless: de {@link TemplateEngine} en het subject-
 * bestand worden eenmalig gestart (static) en delen over instances.
 */
@Component
public class MailTemplates {

    private static final String TEMPLATE_PREFIX = "templates/mail/";
    private static final String SUBJECTS_FILE = "mail-templates.properties";

    private static final TemplateEngine ENGINE = createEngine();
    private static final Properties SUBJECTS = loadSubjects();

    /** Gerenderde e-mail: onderwerp + plain-text + optionele html-body. */
    public record RenderedMail(String subject, String text, String html) {
    }

    /**
     * Rendert het mailtype {@code name} (bv. {@code "password-reset"})
     * met de meegegeven Thymeleaf-variabelen. De template wordt
     * <b>eerst</b> geresolveerd (ontbrekend bestand → uitlegbare
     * {@link org.thymeleaf.exceptions.TemplateInputException}), dáárna
     * het subject gecontroleerd.
     *
     * @throws org.thymeleaf.exceptions.TemplateInputException als
     *         {@code {name}.text} ontbreekt; {@link IllegalStateException}
     *         als er geen subject is opgegeven
     */
    public RenderedMail render(String name, Map<String, Object> vars) {
        Context context = new Context(Locale.ROOT, vars);
        String text = ENGINE.process(name + ".text", context);
        String subject = subjectOf(name);
        String html = hasTemplate(name + ".html")
                ? ENGINE.process(name + ".html", context)
                : null;
        return new RenderedMail(subject, text, html);
    }

    private static String subjectOf(String name) {
        String subject = SUBJECTS.getProperty("mail." + name + ".subject");
        if (subject == null || subject.isBlank()) {
            throw new IllegalStateException("Geen onderwerp voor mailtemplate '" + name
                    + "' — zet mail." + name + ".subject in " + SUBJECTS_FILE);
        }
        return subject.trim();
    }

    private static boolean hasTemplate(String name) {
        return MailTemplates.class.getClassLoader().getResource(TEMPLATE_PREFIX + name) != null;
    }

    private static TemplateEngine createEngine() {
        ClassLoaderTemplateResolver resolver = new ClassLoaderTemplateResolver();
        resolver.setPrefix(TEMPLATE_PREFIX);
        // Suffix expliciet leeg: de template-naam bevat de extensie
        // ({@code naam.text} / {@code naam.html}) — één resolver dekt beide.
        resolver.setSuffix("");
        resolver.setTemplateMode(TemplateMode.HTML);
        resolver.setCharacterEncoding(StandardCharsets.UTF_8.name());

        TemplateEngine engine = new TemplateEngine();
        engine.setTemplateResolver(resolver);
        return engine;
    }

    /**
     * Subjects uit {@code mail-templates.properties}, UTF-8 via
     * {@code Properties.load(Reader)} (de InputStream-variaant leest
     * ISO-8859-1 — het em-dash in de onderwerpen zou kapotgaan).
     */
    private static Properties loadSubjects() {
        try (Reader reader = utf8Reader(SUBJECTS_FILE)) {
            if (reader == null) {
                throw new IllegalStateException(SUBJECTS_FILE + " ontbreekt op de classpath");
            }
            Properties properties = new Properties();
            properties.load(reader);
            return properties;
        } catch (IOException e) {
            throw new IllegalStateException(SUBJECTS_FILE + " kon niet geladen worden", e);
        }
    }

    private static Reader utf8Reader(String resource) {
        InputStream in = MailTemplates.class.getClassLoader().getResourceAsStream(resource);
        return in == null ? null : new InputStreamReader(in, StandardCharsets.UTF_8);
    }
}
