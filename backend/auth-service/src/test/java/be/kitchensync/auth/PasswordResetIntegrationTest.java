package be.kitchensync.auth;

import be.kitchensync.auth.domain.PasswordResetToken;
import be.kitchensync.auth.repository.PasswordResetTokenRepository;
import be.kitchensync.auth.service.PasswordResetService;
import be.kitchensync.auth.service.PasswordResetService.CreatedReset;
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
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.web.client.RestTemplate;
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;

import java.nio.charset.StandardCharsets;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.MessageDigest;
import java.time.Instant;
import java.util.Base64;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Integratie (Testcontainers, echte Postgres) over de wachtwoord-reset-flow
 * uit API.md §3 v0.1.4: request (anti-lek, 202) → confirm (eénmalig, TTL,
 * sessies intrekken). De reset-token is per contract alleen via de e-mail te
 * ontvangen — de test leest hem uit de return van de service (in de testomgeving
 * komt de e-mail niet aan; SMTP is best-effort).
 */
@Testcontainers
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT, properties = {
        "auth.jwt.issuer=kitchensync",
        "auth.jwt.access-token-ttl=PT15M",
        "auth.jwt.refresh-token-ttl=PT1H",
})
class PasswordResetIntegrationTest {

    @Container
    static final PostgreSQLContainer<?> POSTGRES = new PostgreSQLContainer<>("postgres:16")
            .withDatabaseName("authdb")
            .withUsername("kitchensync")
            .withPassword("kitchensync");

    @DynamicPropertySource
    static void overrideProps(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", POSTGRES::getJdbcUrl);
        registry.add("spring.datasource.username", POSTGRES::getUsername);
        registry.add("spring.datasource.password", POSTGRES::getPassword);
        registry.add("auth.jwt.private-key", PasswordResetIntegrationTest::privatePem);
    }

    private static String privatePem() {
        try {
            KeyPairGenerator generator = KeyPairGenerator.getInstance("RSA");
            generator.initialize(2048);
            KeyPair keyPair = generator.generateKeyPair();
            byte[] der = keyPair.getPrivate().getEncoded();
            String base64 = Base64.getMimeEncoder(64, "\n".getBytes()).encodeToString(der);
            return "-----BEGIN PRIVATE KEY-----\n" + base64 + "\n-----END PRIVATE KEY-----\n";
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    @LocalServerPort
    int port;

    @Autowired
    PasswordResetService passwordReset;

    @Autowired
    PasswordResetTokenRepository resetTokens;

    RestTemplate rest;

    @BeforeEach
    void setUp() {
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

    private static HttpHeaders json() {
        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.APPLICATION_JSON);
        return headers;
    }

    private static String uniqueEmail() {
        return "user-" + System.nanoTime() + "@voorbeeld.be";
    }

    private String register(String email, String password) {
        ResponseEntity<Map> registered = rest.postForEntity(url("/auth/register"),
                Map.of("email", email, "password", password), Map.class);
        assertThat(registered.getStatusCode()).isEqualTo(HttpStatus.OK);
        return (String) registered.getBody().get("id");
    }

    // ── request ────────────────────────────────────────────────────────

    @Test
    void requestReturnsSame202ForUnknownAndKnownEmail() {
        String known = uniqueEmail();
        register(known, "wachtwoord123");

        ResponseEntity<Map> unknown = rest.postForEntity(url("/auth/password-reset/request"),
                Map.of("email", "niemand-" + System.nanoTime() + "@voorbeeld.be"), Map.class);
        ResponseEntity<Map> knownResponse = rest.postForEntity(url("/auth/password-reset/request"),
                Map.of("email", known), Map.class);

        // Anti-lek (API.md v0.1.4): status + message zijn identiek.
        assertThat(unknown.getStatusCode()).isEqualTo(HttpStatus.ACCEPTED);
        assertThat(knownResponse.getStatusCode()).isEqualTo(HttpStatus.ACCEPTED);
        assertThat(knownResponse.getBody().get("message")).isEqualTo(unknown.getBody().get("message"));
        assertThat(knownResponse.getBody().get("message"))
                .isEqualTo(PasswordResetService.REQUEST_MESSAGE);
    }

    @Test
    void requestCreatesTokenRowForKnownEmailOnly() {
        String known = uniqueEmail();
        register(known, "wachtwoord123");

        CreatedReset created = passwordReset.request(known);
        assertThat(created).isNotNull();
        assertThat(created.token()).isNotBlank();
        assertThat(resetTokens.findByTokenHash(sha256Hex(created.token()))).isPresent();

        CreatedReset unknown = passwordReset.request("niemand-" + System.nanoTime() + "@voorbeeld.be");
        assertThat(unknown).isNull();
    }

    @Test
    void requestReplacesPreviousActiveToken() {
        String email = uniqueEmail();
        register(email, "wachtwoord123");

        CreatedReset first = passwordReset.request(email);
        CreatedReset second = passwordReset.request(email);

        // Eerste (vervangen) token is dood → 404; tweede werkt → 204.
        ResponseEntity<Void> oldDead = rest.exchange(url("/auth/password-reset/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", first.token(), "newPassword", "nieuwWachtwoord1"), json()), Void.class);
        assertThat(oldDead.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);

        ResponseEntity<Void> newWorks = rest.exchange(url("/auth/password-reset/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", second.token(), "newPassword", "nieuwWachtwoord1"), json()), Void.class);
        assertThat(newWorks.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);
    }

    // ── status (API.md v0.1.5 — read-only, vóór invoer) ───────────────

    @Test
    void statusOfValidTokenIs204() {
        String email = uniqueEmail();
        register(email, "wachtwoord123");
        CreatedReset created = passwordReset.request(email);

        ResponseEntity<Void> status = rest.exchange(
                url("/auth/password-reset/" + created.token() + "/status"), HttpMethod.GET, null, Void.class);
        assertThat(status.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);
    }

    @Test
    void statusOfUnknownTokenIs404() {
        ResponseEntity<Map> unknown = rest.exchange(
                url("/auth/password-reset/onbekendToken123/status"), HttpMethod.GET, null, Map.class);
        assertThat(unknown.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(unknown.getBody().get("code")).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void statusOfExpiredTokenIs410() {
        String email = uniqueEmail();
        String userId = register(email, "wachtwoord123");

        // Eigen token-straat: dezelfde hash mag maar 1x per (shared) test-DB.
        String token = "verlopenStatusToken123";
        resetTokens.save(new PasswordResetToken(
                UUID.randomUUID().toString(), userId, sha256Hex(token), null,
                Instant.now().minusSeconds(10)));

        ResponseEntity<Map> expired = rest.exchange(
                url("/auth/password-reset/" + token + "/status"), HttpMethod.GET, null, Map.class);
        assertThat(expired.getStatusCode()).isEqualTo(HttpStatus.GONE);
        assertThat(expired.getBody().get("code")).isEqualTo("GONE");
    }

    @Test
    void statusOfUsedTokenIs409WithSameMessageAsConfirm() {
        String email = uniqueEmail();
        register(email, "wachtwoord123");
        CreatedReset created = passwordReset.request(email);
        String token = created.token();

        // Token eerst opgebruiken via confirm (204).
        ResponseEntity<Void> ok = rest.exchange(url("/auth/password-reset/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", token, "newPassword", "nieuwWachtwoord1"), json()), Void.class);
        assertThat(ok.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        // Status én confirm geven daarna dezelfde fout (zelfde code én message).
        ResponseEntity<Map> status = rest.exchange(
                url("/auth/password-reset/" + token + "/status"), HttpMethod.GET, null, Map.class);
        ResponseEntity<Map> confirm = rest.exchange(url("/auth/password-reset/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", token, "newPassword", "nieuwWachtwoord1"), json()), Map.class);

        assertThat(status.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
        assertThat(status.getBody().get("code")).isEqualTo("CONFLICT");
        assertThat(confirm.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
        assertThat(status.getBody().get("message")).isEqualTo(confirm.getBody().get("message"));
    }

    @Test
    void statusIsReadonlyAndDoesNotConsumeToken() {
        String email = uniqueEmail();
        register(email, "wachtwoord123");
        CreatedReset created = passwordReset.request(email);
        String token = created.token();

        // Statuscheck (204) gebruikt de link níet op…
        ResponseEntity<Void> first = rest.exchange(
                url("/auth/password-reset/" + token + "/status"), HttpMethod.GET, null, Void.class);
        assertThat(first.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        // …dus confirm slaagt nog steeds.
        ResponseEntity<Void> ok = rest.exchange(url("/auth/password-reset/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", token, "newPassword", "nieuwWachtwoord1"), json()), Void.class);
        assertThat(ok.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);
    }

    // ── confirm ────────────────────────────────────────────────────────

    @Test
    void confirmWithUnknownTokenIs404() {
        ResponseEntity<Map> bad = rest.exchange(url("/auth/password-reset/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", "onbekendToken123", "newPassword", "nieuwWachtwoord1"), json()), Map.class);
        assertThat(bad.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(bad.getBody().get("code")).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void confirmWithExpiredTokenIs410() {
        String email = uniqueEmail();
        String userId = register(email, "wachtwoord123");

        String token = "verlopenToken123";
        resetTokens.save(new PasswordResetToken(
                UUID.randomUUID().toString(), userId, sha256Hex(token), null,
                Instant.now().minusSeconds(10)));

        ResponseEntity<Map> expired = rest.exchange(url("/auth/password-reset/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", token, "newPassword", "nieuwWachtwoord1"), json()), Map.class);
        assertThat(expired.getStatusCode()).isEqualTo(HttpStatus.GONE);
        assertThat(expired.getBody().get("code")).isEqualTo("GONE");
    }

    @Test
    void confirmIsOneTimeAndChangesPassword() {
        String email = uniqueEmail();
        register(email, "wachtwoord123");

        CreatedReset created = passwordReset.request(email);
        String token = created.token();
        Map<String, String> body = Map.of("token", token, "newPassword", "nieuwWachtwoord1");

        // 1e keer → 204.
        ResponseEntity<Void> ok = rest.exchange(url("/auth/password-reset/confirm"), HttpMethod.POST,
                new HttpEntity<>(body, json()), Void.class);
        assertThat(ok.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        // 2e keer (al gebruikt) → 409.
        ResponseEntity<Map> reuse = rest.exchange(url("/auth/password-reset/confirm"), HttpMethod.POST,
                new HttpEntity<>(body, json()), Map.class);
        assertThat(reuse.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
        assertThat(reuse.getBody().get("code")).isEqualTo("CONFLICT");

        // Oud wachtwoord dood, nieuw werkt.
        ResponseEntity<Map> old = rest.postForEntity(url("/auth/login"),
                Map.of("email", email, "password", "wachtwoord123"), Map.class);
        assertThat(old.getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED);

        ResponseEntity<Map> fresh = rest.postForEntity(url("/auth/login"),
                Map.of("email", email, "password", "nieuwWachtwoord1"), Map.class);
        assertThat(fresh.getStatusCode()).isEqualTo(HttpStatus.OK);
    }

    @Test
    void confirmInvalidatesAllSessionsOfTheUser() {
        String email = uniqueEmail();
        String userId = register(email, "wachtwoord123");

        // User met huishouden + actieve refresh-sessie.
        HttpHeaders userHeader = json();
        userHeader.set("X-User-Id", userId);
        ResponseEntity<Map> household = rest.exchange(url("/auth/households"), HttpMethod.POST,
                new HttpEntity<>(Map.of("name", "Testhuis"), userHeader), Map.class);
        assertThat(household.getStatusCode()).isEqualTo(HttpStatus.OK);
        @SuppressWarnings("unchecked")
        List<Map<String, Object>> householdList =
                (List<Map<String, Object>>) household.getBody().get("households");
        String householdId = (String) householdList.get(0).get("householdId");

        ResponseEntity<Map> login = rest.postForEntity(url("/auth/login"),
                Map.of("email", email, "password", "wachtwoord123"), Map.class);
        assertThat(login.getStatusCode()).isEqualTo(HttpStatus.OK);
        String activeRefresh = (String) login.getBody().get("refreshToken");

        // Reset → de actieve sessie is dood (API.md v0.1.4: alle sessies intrekken).
        CreatedReset created = passwordReset.request(email);
        ResponseEntity<Void> ok = rest.exchange(url("/auth/password-reset/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", created.token(), "newPassword", "nieuwWachtwoord1"), json()), Void.class);
        assertThat(ok.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        HttpHeaders refreshHeaders = json();
        refreshHeaders.set("X-User-Id", userId);
        ResponseEntity<Map> refresh = rest.exchange(url("/auth/refresh"), HttpMethod.POST,
                new HttpEntity<>(Map.of("userId", userId, "householdId", householdId,
                        "refreshToken", activeRefresh), refreshHeaders), Map.class);
        assertThat(refresh.getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED);
    }

    @Test
    void confirmRejectsShortPassword() {
        String email = uniqueEmail();
        register(email, "wachtwoord123");
        CreatedReset created = passwordReset.request(email);

        ResponseEntity<Map> bad = rest.exchange(url("/auth/password-reset/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", created.token(), "newPassword", "teKort1"), json()), Map.class);
        assertThat(bad.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(bad.getBody().get("code")).isEqualTo("VALIDATION_ERROR");
    }

    // ── 6-cijferige code + e-mailbinding (API.md v0.1.8) ────────────────

    @Test
    void requestStoresCodeHashAlongsideTokenHash() {
        String email = uniqueEmail();
        register(email, "wachtwoord123");

        CreatedReset created = passwordReset.request(email);
        assertThat(created.code()).matches("\\d{6}");
        // De code leeft in de DB als SHA-256-hash (geen plaintext).
        assertThat(resetTokens.findByCodeHash(sha256Hex(created.code()))).isPresent();
        // Zelfde record: via de code-straat dezelfde user.
        assertThat(resetTokens.findByCodeHash(sha256Hex(created.code())).orElseThrow().getUserId())
                .isEqualTo(created.userId());
    }

    @Test
    void verifyCodeWithMatchingEmailReturnsToken() {
        String email = uniqueEmail();
        register(email, "wachtwoord123");
        CreatedReset created = passwordReset.request(email);

        ResponseEntity<Map> ok = rest.exchange(url("/auth/password-reset/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("email", email, "code", created.code()), json()), Map.class);
        assertThat(ok.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(ok.getBody().get("token")).isInstanceOf(String.class);
        assertThat((String) ok.getBody().get("token")).isNotBlank();
    }

    @Test
    void verifyCodeWithWrongEmailIs404EvenIfCodeIsValid() {
        // De kern van de e-mailbinding: een geldige code van gebruiker A mag
        // níet met het adres van gebruiker B worden gebruikt.
        String emailA = uniqueEmail();
        String emailB = uniqueEmail();
        register(emailA, "wachtwoord123");
        register(emailB, "wachtwoord123");
        CreatedReset createdA = passwordReset.request(emailA);

        // Code A is geldig, maar gepaard met adres B → 404 (dezelfde code
        // als een onbekende code; géén leak van welk deel faalde).
        ResponseEntity<Map> wrongEmail = rest.exchange(url("/auth/password-reset/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("email", emailB, "code", createdA.code()), json()), Map.class);
        assertThat(wrongEmail.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(wrongEmail.getBody().get("code")).isEqualTo("RESOURCE_NOT_FOUND");

        // Code A mét het juiste adres A slaagt wél.
        ResponseEntity<Map> rightEmail = rest.exchange(url("/auth/password-reset/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("email", emailA, "code", createdA.code()), json()), Map.class);
        assertThat(rightEmail.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(rightEmail.getBody().get("token")).isInstanceOf(String.class);
    }

    @Test
    void verifyCodeOfUnknownCodeIs404() {
        String email = uniqueEmail();
        register(email, "wachtwoord123");

        // Code 123456 is nergens vastgelegd.
        ResponseEntity<Map> unknown = rest.exchange(url("/auth/password-reset/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("email", email, "code", "123456"), json()), Map.class);
        assertThat(unknown.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(unknown.getBody().get("code")).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void verifyCodeRequiresEmailAndSixDigitsWith400() {
        String email = uniqueEmail();
        register(email, "wachtwoord123");

        // E-mailadres ontbreekt.
        ResponseEntity<Map> noEmail = rest.exchange(url("/auth/password-reset/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("code", "123456"), json()), Map.class);
        assertThat(noEmail.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(noEmail.getBody().get("code")).isEqualTo("VALIDATION_ERROR");

        // Code te kort.
        ResponseEntity<Map> shortCode = rest.exchange(url("/auth/password-reset/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("email", email, "code", "12345"), json()), Map.class);
        assertThat(shortCode.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);

        // Code met letters.
        ResponseEntity<Map> letters = rest.exchange(url("/auth/password-reset/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("email", email, "code", "12345a"), json()), Map.class);
        assertThat(letters.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
    }

    @Test
    void mintedTokenConfirmsPasswordAndIsOneTime() {
        String email = uniqueEmail();
        register(email, "wachtwoord123");
        CreatedReset created = passwordReset.request(email);

        // Code-check → token.
        ResponseEntity<Map> verified = rest.exchange(url("/auth/password-reset/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("email", email, "code", created.code()), json()), Map.class);
        String token = (String) verified.getBody().get("token");

        // Confirm met de gemitte token → 204; hergebruik → 409.
        ResponseEntity<Void> ok = rest.exchange(url("/auth/password-reset/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", token, "newPassword", "nieuwWachtwoord1"), json()), Void.class);
        assertThat(ok.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        ResponseEntity<Map> reuse = rest.exchange(url("/auth/password-reset/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", token, "newPassword", "nieuwWachtwoord2"), json()), Map.class);
        assertThat(reuse.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
        assertThat(reuse.getBody().get("code")).isEqualTo("CONFLICT");

        // Oud wachtwoord dood, nieuw werkt.
        ResponseEntity<Map> old = rest.postForEntity(url("/auth/login"),
                Map.of("email", email, "password", "wachtwoord123"), Map.class);
        assertThat(old.getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED);

        ResponseEntity<Map> fresh = rest.postForEntity(url("/auth/login"),
                Map.of("email", email, "password", "nieuwWachtwoord1"), Map.class);
        assertThat(fresh.getStatusCode()).isEqualTo(HttpStatus.OK);
    }

    @Test
    void statusOfMintedTokenIs204() {
        // Regressie: het reset-scherm roept de statuscheck aan met de
        // gemitte code-token — die moet dezelfde 204 opleveren als een
        // link-token, niet "Deze link is niet (meer) geldig."
        String email = uniqueEmail();
        register(email, "wachtwoord123");
        CreatedReset created = passwordReset.request(email);

        ResponseEntity<Map> verified = rest.exchange(url("/auth/password-reset/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("email", email, "code", created.code()), json()), Map.class);
        assertThat(verified.getStatusCode()).isEqualTo(HttpStatus.OK);
        String token = (String) verified.getBody().get("token");

        ResponseEntity<Void> status = rest.exchange(
                url("/auth/password-reset/" + token + "/status"), HttpMethod.GET,
                new HttpEntity<>(json()), Void.class);
        assertThat(status.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);
    }

    @Test
    void confirmingViaMintedTokenAlsoKillsTheLink() {
        String email = uniqueEmail();
        register(email, "wachtwoord123");
        CreatedReset created = passwordReset.request(email);

        // Code-check → token, dan confirm met die token (één record)…
        ResponseEntity<Map> verified = rest.exchange(url("/auth/password-reset/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("email", email, "code", created.code()), json()), Map.class);
        String token = (String) verified.getBody().get("token");
        ResponseEntity<Void> ok = rest.exchange(url("/auth/password-reset/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", token, "newPassword", "nieuwWachtwoord1"), json()), Void.class);
        assertThat(ok.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        // …dan is de link van hetzelfde record ook dood (éénmalig).
        ResponseEntity<Map> linkDead = rest.exchange(url("/auth/password-reset/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", created.token(), "newPassword", "nieuwWachtwoord2"), json()), Map.class);
        assertThat(linkDead.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
    }

    @Test
    void verifyCodeDoesNotConsumeTheLink() {
        String email = uniqueEmail();
        register(email, "wachtwoord123");
        CreatedReset created = passwordReset.request(email);

        // Code-check (200 + token) sluit het record níet af…
        ResponseEntity<Map> verified = rest.exchange(url("/auth/password-reset/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("email", email, "code", created.code()), json()), Map.class);
        assertThat(verified.getStatusCode()).isEqualTo(HttpStatus.OK);

        // …dus de link kan nog steeds bevestigen.
        ResponseEntity<Void> ok = rest.exchange(url("/auth/password-reset/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", created.token(), "newPassword", "nieuwWachtwoord1"), json()), Void.class);
        assertThat(ok.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);
    }

    @Test
    void confirmWithoutTokenIs400() {
        String email = uniqueEmail();
        register(email, "wachtwoord123");

        ResponseEntity<Map> bad = rest.exchange(url("/auth/password-reset/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("newPassword", "nieuwWachtwoord1"), json()), Map.class);
        assertThat(bad.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(bad.getBody().get("code")).isEqualTo("VALIDATION_ERROR");
    }

    private static String sha256Hex(String input) {
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            byte[] hash = digest.digest(input.getBytes(StandardCharsets.UTF_8));
            StringBuilder sb = new StringBuilder(hash.length * 2);
            for (byte b : hash) {
                sb.append(Character.forDigit((b >> 4) & 0xF, 16));
                sb.append(Character.forDigit(b & 0xF, 16));
            }
            return sb.toString();
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }
}
