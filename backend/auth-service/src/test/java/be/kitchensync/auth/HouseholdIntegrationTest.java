package be.kitchensync.auth;

import be.kitchensync.auth.domain.Invitation;
import be.kitchensync.auth.domain.InvitationStatus;
import be.kitchensync.auth.repository.InvitationRepository;
import be.kitchensync.auth.service.InvitationService;
import be.kitchensync.auth.web.dto.CreateInvitationRequest;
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

import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.util.Base64;
import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Integratie (Testcontainers, echte Postgres) voor het huishoudendomein uit
 * API.md §3: ledenoverzicht, lid-verwijderen, owner-overdracht, uitnodigingen
 * (aanmaken/lijst/intrekken/accepteren met de "nooit dupliceren"-regel) en
 * kindprofielen.
 *
 * <p>De uitnodigingstoken is per contract alleen via de e-mail te ontvangen —
 * deze test leest hem daarom rechtstreeks uit de repo (zelfde DB).
 */
@Testcontainers
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT, properties = {
        "auth.jwt.issuer=kitchensync",
        "auth.jwt.access-token-ttl=PT15M",
        "auth.jwt.refresh-token-ttl=PT1H",
})
class HouseholdIntegrationTest {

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
        registry.add("auth.jwt.private-key", HouseholdIntegrationTest::privatePem);
    }

    @LocalServerPort
    int port;

    @Autowired
    InvitationRepository invitations;

    @Autowired
    InvitationService invitationService;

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

    private static HttpHeaders json() {
        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.APPLICATION_JSON);
        return headers;
    }

    private static String uniqueEmail() {
        return "user-" + System.nanoTime() + "@voorbeeld.be";
    }

    // ── Setup-helpers ────────────────────────────────────────────────

    /** Register + huishouden + login van de eigenaar. */
    private record SeededOwner(String userId, String householdId, String email) {
    }

    private SeededOwner seedOwner() {
        String email = uniqueEmail();
        ResponseEntity<Map> registered = rest.postForEntity(url("/auth/register"),
                Map.of("email", email, "password", "wachtwoord123"), Map.class);
        assertThat(registered.getStatusCode()).isEqualTo(HttpStatus.OK);
        String userId = (String) registered.getBody().get("id");

        HttpHeaders userHeader = json();
        userHeader.set("X-User-Id", userId);
        ResponseEntity<Map> household = rest.exchange(url("/auth/households"), HttpMethod.POST,
                new HttpEntity<>(Map.of("name", "Testhuis"), userHeader), Map.class);
        assertThat(household.getStatusCode()).isEqualTo(HttpStatus.OK);
        // v0.1.3: createHousehold retourneert een login-payload — de nieuwe
        // huishouden is de isCurrent=true entry.
        @SuppressWarnings("unchecked")
        List<Map<String, Object>> households = (List<Map<String, Object>>) household.getBody().get("households");
        String householdId = households.stream()
                .filter(h -> Boolean.TRUE.equals(h.get("isCurrent")))
                .map(h -> (String) h.get("householdId"))
                .findFirst()
                .orElseThrow();
        return new SeededOwner(userId, householdId, email);
    }

    /** Register; retour de nieuwe userId (standaard-wachtwoord). */
    private String register(String email) {
        ResponseEntity<Map> registered = rest.postForEntity(url("/auth/register"),
                Map.of("email", email, "password", "wachtwoord123"), Map.class);
        assertThat(registered.getStatusCode()).isEqualTo(HttpStatus.OK);
        // Register retourneert een UserResponse (id/email/…) — géén wrapper.
        return (String) registered.getBody().get("id");
    }

    /**
     * Tweede user in hetzelfde huishouden: register → uitnodiging (door eigenaar)
     * → geauthenticeerde acceptatie (v0.1.17: de aanroeper is de aanmaker,
     * er wordt géén account aangemaakt). Retour de userId van de nieuwe lid.
     */
    private String addMember(SeededOwner owner, String email) {
        String memberId = register(email);

        HttpHeaders ownerHeader = json();
        ownerHeader.set("X-User-Id", owner.userId());
        ResponseEntity<Map> inv = rest.exchange(
                url("/auth/households/" + owner.householdId() + "/invitations"), HttpMethod.POST,
                new HttpEntity<>(Map.of("email", email, "note", "kom koken"), ownerHeader), Map.class);
        assertThat(inv.getStatusCode()).isEqualTo(HttpStatus.OK);

        // Token via de (in de product-flow) e-mail; hier rechtstreeks uit de DB.
        String token = invitationTokenFor(email);

        // Acceptatie = geauthenticeerd (X-User-Id) + {token} (API.md §3 v0.1.17).
        HttpHeaders memberHeader = json();
        memberHeader.set("X-User-Id", memberId);
        ResponseEntity<Map> accepted = rest.exchange(
                url("/auth/invitations/accept"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", token), memberHeader), Map.class);
        assertThat(accepted.getStatusCode()).isEqualTo(HttpStatus.OK);
        return memberId;
    }

    // ── Leden ────────────────────────────────────────────────────────

    @Test
    void membersListShowsOwnerAndNewMember() {
        SeededOwner owner = seedOwner();
        String memberEmail = uniqueEmail();
        addMember(owner, memberEmail);

        HttpHeaders h = new HttpHeaders();
        h.set("X-User-Id", owner.userId());
        ResponseEntity<Map> members = rest.exchange(
                url("/auth/households/" + owner.householdId() + "/members"), HttpMethod.GET,
                new HttpEntity<>(h), Map.class);
        assertThat(members.getStatusCode()).isEqualTo(HttpStatus.OK);

        @SuppressWarnings("unchecked")
        List<Map<String, Object>> list = (List<Map<String, Object>>) members.getBody().get("members");
        assertThat(list).hasSize(2);
        assertThat(list.get(0).get("role")).isEqualTo("OWNER");
        assertThat(list).anySatisfy(m -> assertThat(m.get("email")).isEqualTo(memberEmail));
        assertThat(members.getBody().get("children")).as("children-lijst aanwezig").isNotNull();
    }

    @Test
    void membersListIncludesBirthDate() {
        // v0.1.33: GET /auth/households/{id}/members bevat voortaan
        // birthDate? per lid — de planning-service gebruikt maand/dag voor
        // de verjaardag-bonus van het weekmenu.
        SeededOwner owner = seedOwner();

        HttpHeaders h = json();
        h.set("X-User-Id", owner.userId());
        ResponseEntity<Map> patched = rest.exchange(
                url("/auth/me"), HttpMethod.PATCH,
                new HttpEntity<>(Map.of("birthDate", "1985-01-03"), h), Map.class);
        assertThat(patched.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(patched.getBody().get("birthDate")).isEqualTo("1985-01-03");

        HttpHeaders get = new HttpHeaders();
        get.set("X-User-Id", owner.userId());
        ResponseEntity<Map> members = rest.exchange(
                url("/auth/households/" + owner.householdId() + "/members"), HttpMethod.GET,
                new HttpEntity<>(get), Map.class);
        assertThat(members.getStatusCode()).isEqualTo(HttpStatus.OK);
        @SuppressWarnings("unchecked")
        List<Map<String, Object>> list = (List<Map<String, Object>>) members.getBody().get("members");
        assertThat(list).anySatisfy(m -> {
            assertThat(m.get("userId")).isEqualTo(owner.userId());
            assertThat(m.get("birthDate")).isEqualTo("1985-01-03");
        });
    }

    @Test
    void membersOfForeignHouseholdIs404() {
        SeededOwner ownerA = seedOwner();
        SeededOwner ownerB = seedOwner();

        HttpHeaders h = new HttpHeaders();
        h.set("X-User-Id", ownerB.userId());
        ResponseEntity<Map> foreign = rest.exchange(
                url("/auth/households/" + ownerA.householdId() + "/members"), HttpMethod.GET,
                new HttpEntity<>(h), Map.class);
        assertThat(foreign.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(foreign.getBody().get("code")).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void memberRemovalRules() {
        SeededOwner owner = seedOwner();
        String memberEmail = uniqueEmail();
        String memberUserId = addMember(owner, memberEmail);

        // Lid mag de eigenaar niet verwijderen → 403
        HttpHeaders memberHeader = new HttpHeaders();
        memberHeader.set("X-User-Id", memberUserId);
        ResponseEntity<Void> forbidden = rest.exchange(
                url("/auth/households/" + owner.householdId() + "/members/" + owner.userId()),
                HttpMethod.DELETE, new HttpEntity<>(memberHeader), Void.class);
        assertThat(forbidden.getStatusCode()).isEqualTo(HttpStatus.FORBIDDEN);

        // Eigenaar verwijdert het lid → 204, daarna weg uit de lijst
        HttpHeaders ownerHeader = new HttpHeaders();
        ownerHeader.set("X-User-Id", owner.userId());
        ResponseEntity<Void> removed = rest.exchange(
                url("/auth/households/" + owner.householdId() + "/members/" + memberUserId),
                HttpMethod.DELETE, new HttpEntity<>(ownerHeader), Void.class);
        assertThat(removed.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        ResponseEntity<Map> after = rest.exchange(
                url("/auth/households/" + owner.householdId() + "/members"), HttpMethod.GET,
                new HttpEntity<>(ownerHeader), Map.class);
        @SuppressWarnings("unchecked")
        List<Map<String, Object>> list = (List<Map<String, Object>>) after.getBody().get("members");
        assertThat(list).hasSize(1);

        // Eigenaar verwijdert zichzelf → 409 (erst overdragen)
        ResponseEntity<Map> self = rest.exchange(
                url("/auth/households/" + owner.householdId() + "/members/" + owner.userId()),
                HttpMethod.DELETE, new HttpEntity<>(ownerHeader), Map.class);
        assertThat(self.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
    }

    @Test
    void transferOwnerThenOldOwnerLosesOwnerRights() {
        SeededOwner owner = seedOwner();
        String memberEmail = uniqueEmail();
        String memberUserId = addMember(owner, memberEmail);

        // Overdracht (204, atomaar: eigenaar → MEMBER, doel → OWNER)
        HttpHeaders ownerHeader = new HttpHeaders();
        ownerHeader.set("X-User-Id", owner.userId());
        ResponseEntity<Void> transfer = rest.exchange(
                url("/auth/households/" + owner.householdId() + "/transfer-owner"), HttpMethod.POST,
                new HttpEntity<>(Map.of("toUserId", memberUserId), ownerHeader), Void.class);
        assertThat(transfer.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        // Oude eigenaar mag het huishouden nu niet meer verwijderen → 403
        ResponseEntity<Void> notOwner = rest.exchange(
                url("/auth/households/" + owner.householdId()), HttpMethod.DELETE,
                new HttpEntity<>(ownerHeader), Void.class);
        assertThat(notOwner.getStatusCode()).isEqualTo(HttpStatus.FORBIDDEN);

        // Nieuwe eigenaar wél → 204; huishouden is verdwenen voor de overigen
        HttpHeaders memberHeader = new HttpHeaders();
        memberHeader.set("X-User-Id", memberUserId);
        ResponseEntity<Void> deleted = rest.exchange(
                url("/auth/households/" + owner.householdId()), HttpMethod.DELETE,
                new HttpEntity<>(memberHeader), Void.class);
        assertThat(deleted.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        ResponseEntity<Map> gone = rest.exchange(
                url("/auth/households/" + owner.householdId() + "/members"), HttpMethod.GET,
                new HttpEntity<>(ownerHeader), Map.class);
        assertThat(gone.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
    }

    @Test
    void transferToNonMemberIs409() {
        SeededOwner owner = seedOwner();

        HttpHeaders ownerHeader = new HttpHeaders();
        ownerHeader.set("X-User-Id", owner.userId());
        ResponseEntity<Map> bad = rest.exchange(
                url("/auth/households/" + owner.householdId() + "/transfer-owner"), HttpMethod.POST,
                new HttpEntity<>(Map.of("toUserId", java.util.UUID.randomUUID().toString()), ownerHeader), Map.class);
        assertThat(bad.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
    }

    // ── Uitnodigingen ────────────────────────────────────────────────

    @Test
    void invitationLifecycleCreateListRevoke() {
        SeededOwner owner = seedOwner();
        String invited = uniqueEmail();

        HttpHeaders ownerHeader = new HttpHeaders();
        ownerHeader.set("X-User-Id", owner.userId());
        ResponseEntity<Map> created = rest.exchange(
                url("/auth/households/" + owner.householdId() + "/invitations"), HttpMethod.POST,
                new HttpEntity<>(Map.of("email", invited), ownerHeader), Map.class);
        assertThat(created.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(created.getBody().get("invitationId")).isNotNull();
        assertThat(created.getBody().get("email")).isEqualTo(invited);
        assertThat(created.getBody().get("expiresAt")).isNotNull();

        // Openstaande uitnodigingen staan in de lijst
        ResponseEntity<List> pending = rest.exchange(
                url("/auth/households/" + owner.householdId() + "/invitations"), HttpMethod.GET,
                new HttpEntity<>(ownerHeader), List.class);
        assertThat(pending.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(pending.getBody()).hasSize(1);

        // Intrekken → 204, daarna leeg
        String invitationId = ((Map<String, Object>) pending.getBody().get(0)).get("invitationId").toString();
        ResponseEntity<Void> revoked = rest.exchange(
                url("/auth/households/" + owner.householdId() + "/invitations/" + invitationId),
                HttpMethod.DELETE, new HttpEntity<>(ownerHeader), Void.class);
        assertThat(revoked.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        ResponseEntity<List> after = rest.exchange(
                url("/auth/households/" + owner.householdId() + "/invitations"), HttpMethod.GET,
                new HttpEntity<>(ownerHeader), List.class);
        assertThat(after.getBody()).isEmpty();
    }

    // v0.1.17: acceptatie is geauthenticeerd (X-User-Id = de aanroeper) en
    // maakt géén account aan; machtiging = {token} óf {code, email}.

    @Test
    void acceptWithTokenLinksLoggedInUserAsMember() {
        SeededOwner owner = seedOwner();
        String invited = uniqueEmail();
        // Account bestond al (de app is vóór acceptatie altijd ingelogd).
        String memberId = register(invited);

        HttpHeaders ownerHeader = new HttpHeaders();
        ownerHeader.set("X-User-Id", owner.userId());
        rest.exchange(url("/auth/households/" + owner.householdId() + "/invitations"), HttpMethod.POST,
                new HttpEntity<>(Map.of("email", invited), ownerHeader), Map.class);
        String token = invitationTokenFor(invited);

        // Geauthenticeerde acceptatie met de link-token; login-payload als retour.
        HttpHeaders memberHeader = new HttpHeaders();
        memberHeader.set("X-User-Id", memberId);
        ResponseEntity<Map> accepted = rest.exchange(
                url("/auth/invitations/accept"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", token), memberHeader), Map.class);
        assertThat(accepted.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(accepted.getBody().get("accessToken")).isNotNull();
        assertThat(accepted.getBody().get("households")).as("huishoudenslijst in de payload").isNotNull();

        // Heracceptatie → 409 (nooit dupliceren)
        ResponseEntity<Map> twice = rest.exchange(
                url("/auth/invitations/accept"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", token), memberHeader), Map.class);
        assertThat(twice.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);

        // Inloggen met het (reeds bestaande) account lukt nog steeds
        ResponseEntity<Map> login = rest.postForEntity(url("/auth/login"),
                Map.of("email", invited, "password", "wachtwoord123"), Map.class);
        assertThat(login.getStatusCode()).isEqualTo(HttpStatus.OK);
    }

    @Test
    void acceptWithCodeAndEmailLinksLoggedInUser() {
        SeededOwner owner = seedOwner();
        String invited = uniqueEmail();
        String memberId = register(invited);

        // Via de service: de plaintext-code is in de product-flow alleen in de
        // e-mail; die komt in de testomgeving niet aan (zelfde patroon als
        // de reset-flow).
        InvitationService.CreatedInvitation created = invitationService.create(
                owner.householdId(), owner.userId(), new CreateInvitationRequest(invited, null));
        assertThat(created.code()).matches("\\d{6}");

        HttpHeaders memberHeader = new HttpHeaders();
        memberHeader.set("X-User-Id", memberId);
        ResponseEntity<Map> ok = rest.exchange(
                url("/auth/invitations/accept"), HttpMethod.POST,
                new HttpEntity<>(Map.of("code", created.code(), "email", invited), memberHeader), Map.class);
        assertThat(ok.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(ok.getBody().get("accessToken")).isNotNull();

        // Heracceptatie → 409 (éénmalig, code én token sluiten hetzelfde record af)
        ResponseEntity<Map> twice = rest.exchange(
                url("/auth/invitations/accept"), HttpMethod.POST,
                new HttpEntity<>(Map.of("code", created.code(), "email", invited), memberHeader), Map.class);
        assertThat(twice.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
    }

    @Test
    void acceptCodeOfOtherEmailIs404EvenIfCodeIsValid() {
        // De kern van de e-mailbinding: een geldige code mag níet met een
        // ander adres worden gepaard — zelfde 404 als een onbekende code.
        SeededOwner owner = seedOwner();
        String invited = uniqueEmail();
        String memberId = register(invited);
        InvitationService.CreatedInvitation created = invitationService.create(
                owner.householdId(), owner.userId(), new CreateInvitationRequest(invited, null));

        HttpHeaders memberHeader = new HttpHeaders();
        memberHeader.set("X-User-Id", memberId);
        ResponseEntity<Map> wrongEmail = rest.exchange(
                url("/auth/invitations/accept"), HttpMethod.POST,
                new HttpEntity<>(Map.of("code", created.code(), "email", uniqueEmail()), memberHeader), Map.class);
        assertThat(wrongEmail.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(wrongEmail.getBody().get("code")).isEqualTo("RESOURCE_NOT_FOUND");

        // Het juiste adres wél
        ResponseEntity<Map> rightEmail = rest.exchange(
                url("/auth/invitations/accept"), HttpMethod.POST,
                new HttpEntity<>(Map.of("code", created.code(), "email", invited), memberHeader), Map.class);
        assertThat(rightEmail.getStatusCode()).isEqualTo(HttpStatus.OK);
    }

    @Test
    void acceptUnknownTokenIs404() {
        String memberId = register(uniqueEmail());
        HttpHeaders memberHeader = new HttpHeaders();
        memberHeader.set("X-User-Id", memberId);
        ResponseEntity<Map> bad = rest.exchange(
                url("/auth/invitations/accept"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", "niet-geen-token"), memberHeader), Map.class);
        assertThat(bad.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(bad.getBody().get("code")).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void acceptWithoutCredentialIs400() {
        String memberId = register(uniqueEmail());
        HttpHeaders memberHeader = new HttpHeaders();
        memberHeader.set("X-User-Id", memberId);
        ResponseEntity<Map> bad = rest.exchange(
                url("/auth/invitations/accept"), HttpMethod.POST,
                new HttpEntity<>(Map.of(), memberHeader), Map.class);
        assertThat(bad.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(bad.getBody().get("code")).isEqualTo("VALIDATION_ERROR");
    }

    @Test
    void createInvitationForExistingMemberIs409() {
        SeededOwner owner = seedOwner();

        HttpHeaders ownerHeader = new HttpHeaders();
        ownerHeader.set("X-User-Id", owner.userId());
        ResponseEntity<Map> dup = rest.exchange(
                url("/auth/households/" + owner.householdId() + "/invitations"), HttpMethod.POST,
                new HttpEntity<>(Map.of("email", owner.email()), ownerHeader), Map.class);
        assertThat(dup.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
    }

    // ── Kindprofielen ────────────────────────────────────────────────

    @Test
    void childProfileCrud() {
        SeededOwner owner = seedOwner();
        String base = url("/auth/households/" + owner.householdId() + "/children");

        HttpHeaders h = json();
        h.set("X-User-Id", owner.userId());

        ResponseEntity<Map> created = rest.exchange(base, HttpMethod.POST,
                new HttpEntity<>(Map.of(
                        "name", "Lotte",
                        "birthDate", "2019-04-12",
                        "allergens", List.of("noten"),
                        "avoidProducts", List.of("prod-kaas")), h), Map.class);
        assertThat(created.getStatusCode()).isEqualTo(HttpStatus.OK);
        String childId = (String) created.getBody().get("childId");
        assertThat(created.getBody().get("name")).isEqualTo("Lotte");
        assertThat((List<?>) created.getBody().get("allergens")).hasSize(1);
        assertThat((List<?>) created.getBody().get("avoidProducts")).hasSize(1);

        ResponseEntity<List> list = rest.exchange(base, HttpMethod.GET, new HttpEntity<>(h), List.class);
        assertThat(list.getBody()).hasSize(1);

        ResponseEntity<Map> patched = rest.exchange(base + "/" + childId, HttpMethod.PATCH,
                new HttpEntity<>(Map.of("name", "Lotte van der Zaan"), jsonHeaderOf(owner)), Map.class);
        assertThat(patched.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(patched.getBody().get("name")).isEqualTo("Lotte van der Zaan");
        // PATCH raakt ongenoemde velden niet aan
        assertThat(patched.getBody().get("birthDate")).isEqualTo("2019-04-12");

        // avoidProducts (v0.1.22): tri-state — null = ongewijzigd, [] = wissen;
        // raakt allergens niet aan.
        ResponseEntity<Map> extended = rest.exchange(base + "/" + childId, HttpMethod.PATCH,
                new HttpEntity<>(Map.of("avoidProducts", List.of("prod-kaas", "prod-melk")),
                        jsonHeaderOf(owner)), Map.class);
        assertThat(extended.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat((List<?>) extended.getBody().get("avoidProducts")).hasSize(2);
        assertThat((List<?>) extended.getBody().get("allergens")).hasSize(1);

        ResponseEntity<Map> cleared = rest.exchange(base + "/" + childId, HttpMethod.PATCH,
                new HttpEntity<>(Map.of("avoidProducts", List.of()), jsonHeaderOf(owner)), Map.class);
        assertThat((List<?>) cleared.getBody().get("avoidProducts")).isEmpty();
        assertThat((List<?>) cleared.getBody().get("allergens")).hasSize(1);

        ResponseEntity<Void> deleted = rest.exchange(base + "/" + childId, HttpMethod.DELETE,
                new HttpEntity<>(h), Void.class);
        assertThat(deleted.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        ResponseEntity<List> after = rest.exchange(base, HttpMethod.GET, new HttpEntity<>(h), List.class);
        assertThat(after.getBody()).isEmpty();
    }

    @Test
    void childProfileOfForeignHouseholdIs404() {
        SeededOwner ownerA = seedOwner();
        SeededOwner ownerB = seedOwner();

        HttpHeaders h = json();
        h.set("X-User-Id", ownerB.userId());
        ResponseEntity<Void> foreign = rest.exchange(
                url("/auth/households/" + ownerA.householdId() + "/children/123"), HttpMethod.DELETE,
                new HttpEntity<>(h), Void.class);
        assertThat(foreign.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
    }

    // ── Test-helpers ─────────────────────────────────────────────────

    private HttpHeaders jsonHeaderOf(SeededOwner owner) {
        HttpHeaders h = json();
        h.set("X-User-Id", owner.userId());
        return h;
    }

    private String invitationTokenFor(String email) {
        return invitations.findAll().stream()
                .filter(i -> i.getEmail().equals(email) && i.getStatus() == InvitationStatus.PENDING)
                .findFirst().map(Invitation::getToken).orElseThrow();
    }
}
