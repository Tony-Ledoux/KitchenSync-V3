package be.kitchensync.auth;

import be.kitchensync.auth.domain.EmailChangeToken;
import be.kitchensync.auth.repository.EmailChangeTokenRepository;
import be.kitchensync.auth.service.EmailChangeService;
import be.kitchensync.auth.service.EmailChangeService.CreatedChange;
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
 * Integratie (Testcontainers, echte Postgres) over de e-mail-wijzigingsflow
 * uit API.md §3 v0.1.13:
 *
 * <ul>
 *   <li>{@code POST /auth/me/email-change} (auth'd, X-User-Id) — bestaand
 *       adres → 409 · eigen adres → 400 · vrij adres → 202 + record;</li>
 *   <li>{@code POST /auth/email-change/verify-code} (publiek) — onbekende
 *       code 404 · code van ander adres 404 (géén leak) · correcte code →
 *       gemitte token;</li>
 *   <li>{@code POST /auth/email-change/confirm} (publiek) — e-mail
 *       gewijzigd · adres tussentijds ingepakt → 409 · dubbel-gebruik → 409 ·
 *       verlopen → 410 · alle refresh-sessies ingetrokken;</li>
 *   <li>{@code GET /auth/email-change/{token}/status} (publiek) —
 *       read-only, zelfde codes als confirm.</li>
 * </ul>
 *
 * <p>De token/code zijn per contract alleen via de e-mail te ontvangen —
 * de test leest ze uit de return van de service (in de testomgeving komt
 * de e-mail niet aan; SMTP is best-effort), zelfde aanpak als
 * {@code PasswordResetIntegrationTest}.
 */
@Testcontainers
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT, properties = {
        "auth.jwt.issuer=kitchensync",
        "auth.jwt.access-token-ttl=PT15M",
        "auth.jwt.refresh-token-ttl=PT1H",
})
class EmailChangeFlowIntegrationTest {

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
        registry.add("auth.jwt.private-key", EmailChangeFlowIntegrationTest::privatePem);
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
    EmailChangeService emailChange;

    @Autowired
    EmailChangeTokenRepository emailChanges;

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

    // ── request (POST /auth/me/email-change, auth'd) ─────────────────

    @Test
    void requestExistingEmailIs409Conflict() {
        String email = uniqueEmail();
        String taken = uniqueEmail();
        String userId = register(email, "wachtwoord123");
        register(taken, "wachtwoord123");

        HttpHeaders headers = json();
        headers.set("X-User-Id", userId);
        ResponseEntity<Map> conflict = rest.exchange(url("/auth/me/email-change"), HttpMethod.POST,
                new HttpEntity<>(Map.of("newEmail", taken), headers), Map.class);
        assertThat(conflict.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
        assertThat(conflict.getBody().get("code")).isEqualTo("CONFLICT");
        assertThat((String) conflict.getBody().get("message")).contains("al in gebruik");

        // Het adres van de user is ongewijzigd.
        HttpHeaders meHeaders = new HttpHeaders();
        meHeaders.set("X-User-Id", userId);
        ResponseEntity<Map> me = rest.exchange(url("/auth/me"), HttpMethod.GET,
                new HttpEntity<>(meHeaders), Map.class);
        assertThat(me.getBody().get("email")).isEqualTo(email);
    }

    @Test
    void requestOwnEmailIs400() {
        String email = uniqueEmail();
        String userId = register(email, "wachtwoord123");

        HttpHeaders headers = json();
        headers.set("X-User-Id", userId);
        ResponseEntity<Map> bad = rest.exchange(url("/auth/me/email-change"), HttpMethod.POST,
                new HttpEntity<>(Map.of("newEmail", email), headers), Map.class);
        assertThat(bad.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(bad.getBody().get("code")).isEqualTo("VALIDATION_ERROR");
    }

    @Test
    void requestFreeAddressReturns202WithMessageAndStoresHashes() {
        String email = uniqueEmail();
        String newEmail = uniqueEmail();
        String userId = register(email, "wachtwoord123");

        // HTTP-straat: 202 + melding met het nieuwe adres.
        HttpHeaders headers = json();
        headers.set("X-User-Id", userId);
        ResponseEntity<Map> created = rest.exchange(url("/auth/me/email-change"), HttpMethod.POST,
                new HttpEntity<>(Map.of("newEmail", newEmail), headers), Map.class);
        assertThat(created.getStatusCode()).isEqualTo(HttpStatus.ACCEPTED);
        assertThat((String) created.getBody().get("message")).contains(newEmail);

        // Service-straat: plaintext token/code + record in de DB met alleen
        // hashes (géén plaintext) + beide adressen + nog niet gebruikt.
        CreatedChange change = emailChange.request(userId, uniqueEmail());
        assertThat(change.token()).isNotBlank();
        assertThat(change.code()).matches("\\d{6}");
        assertThat(change.oldEmail()).isEqualTo(email);
        assertThat(change.newEmail()).isNotEqualTo(email);

        EmailChangeToken row = emailChanges.findByTokenHash(sha256Hex(change.token()))
                .orElseThrow(() -> new AssertionError("Record ontbreekt in de DB"));
        assertThat(row.getUserId()).isEqualTo(userId);
        assertThat(row.getNewEmail()).isEqualTo(change.newEmail());
        assertThat(row.getOldEmail()).isEqualTo(email);
        assertThat(row.getTokenHash()).hasSize(64);
        assertThat(row.getCodeHash()).hasSize(64);
        assertThat(row.getConfirmTokenHash()).isNull();
        assertThat(row.getUsedAt()).isNull();
    }

    // ── verify-code (publiek, code + e-mailbinding) ──────────────────

    @Test
    void verifyCodeWithMatchingNewEmailReturnsToken() {
        String email = uniqueEmail();
        String userId = register(email, "wachtwoord123");
        CreatedChange created = emailChange.request(userId, uniqueEmail());

        ResponseEntity<Map> ok = rest.exchange(url("/auth/email-change/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("newEmail", created.newEmail(), "code", created.code()), json()), Map.class);
        assertThat(ok.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat((String) ok.getBody().get("token")).isNotBlank();
    }

    @Test
    void verifyCodeOfOtherUsersCodeIs404EvenIfCodeIsValid() {
        // De kern van de e-mailbinding: een geldige code van user A mag
        // níet met het nieuwe adres van user B worden gepaard.
        String emailA = uniqueEmail();
        String emailB = uniqueEmail();
        String userA = register(emailA, "wachtwoord123");
        String userB = register(emailB, "wachtwoord123");
        CreatedChange createdA = emailChange.request(userA, uniqueEmail());
        String newEmailB = uniqueEmail();
        emailChange.request(userB, newEmailB);

        // Code A is geldig, maar gepaard met adres B → 404 (gelijk aan een
        // onbekende code; géén leak van welk deel faalde).
        ResponseEntity<Map> wrongEmail = rest.exchange(url("/auth/email-change/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("newEmail", newEmailB, "code", createdA.code()), json()), Map.class);
        assertThat(wrongEmail.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(wrongEmail.getBody().get("code")).isEqualTo("RESOURCE_NOT_FOUND");

        // Code A mét het juiste adres slaagt wél.
        ResponseEntity<Map> rightEmail = rest.exchange(url("/auth/email-change/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("newEmail", createdA.newEmail(), "code", createdA.code()), json()), Map.class);
        assertThat(rightEmail.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat((String) rightEmail.getBody().get("token")).isNotBlank();
    }

    @Test
    void verifyCodeOfUnknownCodeIs404() {
        String email = uniqueEmail();
        String userId = register(email, "wachtwoord123");
        CreatedChange created = emailChange.request(userId, uniqueEmail());

        ResponseEntity<Map> unknown = rest.exchange(url("/auth/email-change/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("newEmail", created.newEmail(), "code", "123456"), json()), Map.class);
        assertThat(unknown.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(unknown.getBody().get("code")).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void verifyCodeRequiresNewEmailAndSixDigitsWith400() {
        String email = uniqueEmail();
        String userId = register(email, "wachtwoord123");
        CreatedChange created = emailChange.request(userId, uniqueEmail());

        // E-mailadres ontbreekt.
        ResponseEntity<Map> noEmail = rest.exchange(url("/auth/email-change/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("code", "123456"), json()), Map.class);
        assertThat(noEmail.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(noEmail.getBody().get("code")).isEqualTo("VALIDATION_ERROR");

        // Code te kort.
        ResponseEntity<Map> shortCode = rest.exchange(url("/auth/email-change/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("newEmail", created.newEmail(), "code", "12345"), json()), Map.class);
        assertThat(shortCode.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
    }

    // ── confirm (publiek, éénmalig) ──────────────────────────────────

    @Test
    void confirmViaMintedTokenChangesEmailAndIsOneTime() {
        String email = uniqueEmail();
        String userId = register(email, "wachtwoord123");
        CreatedChange created = emailChange.request(userId, uniqueEmail());

        // 1. Code-check → gemitte token.
        ResponseEntity<Map> verified = rest.exchange(url("/auth/email-change/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("newEmail", created.newEmail(), "code", created.code()), json()), Map.class);
        assertThat(verified.getStatusCode()).isEqualTo(HttpStatus.OK);
        String token = (String) verified.getBody().get("token");

        // 2. Bevestiging → 204.
        ResponseEntity<Void> ok = rest.exchange(url("/auth/email-change/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", token), json()), Void.class);
        assertThat(ok.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        // 3. E-mail is gewijzigd.
        HttpHeaders meHeaders = new HttpHeaders();
        meHeaders.set("X-User-Id", userId);
        ResponseEntity<Map> me = rest.exchange(url("/auth/me"), HttpMethod.GET,
                new HttpEntity<>(meHeaders), Map.class);
        assertThat(me.getBody().get("email")).isEqualTo(created.newEmail());

        // 4. Hergebruik → 409 (éénmalig).
        ResponseEntity<Map> reuse = rest.exchange(url("/auth/email-change/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", token), json()), Map.class);
        assertThat(reuse.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
        assertThat(reuse.getBody().get("code")).isEqualTo("CONFLICT");
    }

    @Test
    void confirmViaDeepLinkTokenWithoutCodeCheck() {
        String email = uniqueEmail();
        String userId = register(email, "wachtwoord123");
        CreatedChange created = emailChange.request(userId, uniqueEmail());

        // Deep-link-flow: de link-token direct voor confirm.
        ResponseEntity<Void> ok = rest.exchange(url("/auth/email-change/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", created.token()), json()), Void.class);
        assertThat(ok.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        HttpHeaders meHeaders = new HttpHeaders();
        meHeaders.set("X-User-Id", userId);
        ResponseEntity<Map> me = rest.exchange(url("/auth/me"), HttpMethod.GET,
                new HttpEntity<>(meHeaders), Map.class);
        assertThat(me.getBody().get("email")).isEqualTo(created.newEmail());
    }

    @Test
    void confirmWithUnknownTokenIs404() {
        ResponseEntity<Map> bad = rest.exchange(url("/auth/email-change/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", "onbekendeToken123"), json()), Map.class);
        assertThat(bad.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(bad.getBody().get("code")).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void confirmWithExpiredTokenIs410() {
        String email = uniqueEmail();
        String userId = register(email, "wachtwoord123");

        // Eigen token-straat: verlopen record rechtstreeks in de DB.
        String token = "verlopenEmailChange123";
        emailChanges.save(new EmailChangeToken(
                UUID.randomUUID().toString(), userId, email, uniqueEmail(),
                sha256Hex(token), null, Instant.now().minusSeconds(10)));

        ResponseEntity<Map> expired = rest.exchange(url("/auth/email-change/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", token), json()), Map.class);
        assertThat(expired.getStatusCode()).isEqualTo(HttpStatus.GONE);
        assertThat(expired.getBody().get("code")).isEqualTo("GONE");
    }

    @Test
    void confirmWhenNewEmailTakenInBetweenIs409AndKeepsOldEmail() {
        String email = uniqueEmail();
        String target = uniqueEmail();
        String userId = register(email, "wachtwoord123");

        // 1. Aanvragen: adres is (nog) vrij → record + plaintext token.
        CreatedChange created = emailChange.request(userId, target);

        // 2. Tussen request en confirm: iemand registreert op het adres.
        register(target, "wachtwoord123");

        // 3. Confirm → 409 (re-check op het moment van bevestiging).
        ResponseEntity<Map> conflict = rest.exchange(url("/auth/email-change/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", created.token()), json()), Map.class);
        assertThat(conflict.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
        assertThat(conflict.getBody().get("code")).isEqualTo("CONFLICT");

        // Het oude adres is intact.
        HttpHeaders meHeaders = new HttpHeaders();
        meHeaders.set("X-User-Id", userId);
        ResponseEntity<Map> me = rest.exchange(url("/auth/me"), HttpMethod.GET,
                new HttpEntity<>(meHeaders), Map.class);
        assertThat(me.getBody().get("email")).isEqualTo(email);
    }

    @Test
    void confirmRevokesAllRefreshSessionsOfTheUser() {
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

        // Wijziging bevestigen → alle sessies dood (e-mail = login-identiteit).
        CreatedChange created = emailChange.request(userId, uniqueEmail());
        ResponseEntity<Void> ok = rest.exchange(url("/auth/email-change/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", created.token()), json()), Void.class);
        assertThat(ok.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        HttpHeaders refreshHeaders = json();
        refreshHeaders.set("X-User-Id", userId);
        ResponseEntity<Map> refresh = rest.exchange(url("/auth/refresh"), HttpMethod.POST,
                new HttpEntity<>(Map.of("userId", userId, "householdId", householdId,
                        "refreshToken", activeRefresh), refreshHeaders), Map.class);
        assertThat(refresh.getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED);
    }

    @Test
    void newRequestReplacesPreviousActiveOne() {
        String email = uniqueEmail();
        String userId = register(email, "wachtwoord123");

        CreatedChange first = emailChange.request(userId, uniqueEmail());
        CreatedChange second = emailChange.request(userId, uniqueEmail());

        // Eerste (vervangen) token is dood → 404; tweede werkt → 204.
        ResponseEntity<Map> oldDead = rest.exchange(url("/auth/email-change/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", first.token()), json()), Map.class);
        assertThat(oldDead.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);

        ResponseEntity<Void> newWorks = rest.exchange(url("/auth/email-change/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", second.token()), json()), Void.class);
        assertThat(newWorks.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);
    }

    // ── status (publiek, read-only) ─────────────────────────────────

    @Test
    void statusOfValidTokenIs204AndDoesNotConsume() {
        String email = uniqueEmail();
        String userId = register(email, "wachtwoord123");
        CreatedChange created = emailChange.request(userId, uniqueEmail());

        // Statuscheck (204) gebruikt de machtiging níet op…
        ResponseEntity<Void> first = rest.exchange(
                url("/auth/email-change/" + created.token() + "/status"), HttpMethod.GET,
                new HttpEntity<>(json()), Void.class);
        assertThat(first.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        // …dus confirm slaagt nog steeds.
        ResponseEntity<Void> ok = rest.exchange(url("/auth/email-change/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", created.token()), json()), Void.class);
        assertThat(ok.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);
    }

    @Test
    void statusOfUsedTokenIs409WithSameMessageAsConfirm() {
        String email = uniqueEmail();
        String userId = register(email, "wachtwoord123");
        CreatedChange created = emailChange.request(userId, uniqueEmail());
        String token = created.token();

        ResponseEntity<Void> ok = rest.exchange(url("/auth/email-change/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", token), json()), Void.class);
        assertThat(ok.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        ResponseEntity<Map> status = rest.exchange(
                url("/auth/email-change/" + token + "/status"), HttpMethod.GET,
                new HttpEntity<>(json()), Map.class);
        ResponseEntity<Map> confirm = rest.exchange(url("/auth/email-change/confirm"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", token), json()), Map.class);

        assertThat(status.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
        assertThat(status.getBody().get("code")).isEqualTo("CONFLICT");
        assertThat(confirm.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
        assertThat(status.getBody().get("message")).isEqualTo(confirm.getBody().get("message"));
    }

    @Test
    void statusOfUnknownTokenIs404() {
        ResponseEntity<Map> unknown = rest.exchange(
                url("/auth/email-change/onbekendToken123/status"), HttpMethod.GET,
                new HttpEntity<>(json()), Map.class);
        assertThat(unknown.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(unknown.getBody().get("code")).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void statusOfMintedTokenIs204() {
        // Het verificatie-scherm roept de statuscheck aan met de gemitte
        // code-token — die moet dezelfde 204 opleveren als een link-token
        // (zelfde regels als confirm, zelfde aanpak als v0.1.9 reset).
        String email = uniqueEmail();
        String userId = register(email, "wachtwoord123");
        CreatedChange created = emailChange.request(userId, uniqueEmail());

        ResponseEntity<Map> verified = rest.exchange(url("/auth/email-change/verify-code"), HttpMethod.POST,
                new HttpEntity<>(Map.of("newEmail", created.newEmail(), "code", created.code()), json()), Map.class);
        assertThat(verified.getStatusCode()).isEqualTo(HttpStatus.OK);
        String token = (String) verified.getBody().get("token");

        ResponseEntity<Void> status = rest.exchange(
                url("/auth/email-change/" + token + "/status"), HttpMethod.GET,
                new HttpEntity<>(json()), Void.class);
        assertThat(status.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);
    }

    // ── PATCH /auth/me: e-mail is eruit (v0.1.13) ────────────────────

    @Test
    void patchMeNoLongerAcceptsEmail() {
        String email = uniqueEmail();
        String newEmail = uniqueEmail();
        String userId = register(email, "wachtwoord123");

        // De email-branch is uit het contract: een meegestuurde email
        // wordt genegeerd (unknown property), de overige velden werken.
        HttpHeaders headers = json();
        headers.set("X-User-Id", userId);
        ResponseEntity<Map> patched = rest.exchange(url("/auth/me"), HttpMethod.PATCH,
                new HttpEntity<>(Map.of("name", "Tony", "email", newEmail), headers), Map.class);
        assertThat(patched.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(patched.getBody().get("name")).isEqualTo("Tony");

        // Het adres is ongewijzigd (uitsluitend via de verificatie-flow).
        HttpHeaders meHeaders = new HttpHeaders();
        meHeaders.set("X-User-Id", userId);
        ResponseEntity<Map> me = rest.exchange(url("/auth/me"), HttpMethod.GET,
                new HttpEntity<>(meHeaders), Map.class);
        assertThat(me.getBody().get("email")).isEqualTo(email);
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
