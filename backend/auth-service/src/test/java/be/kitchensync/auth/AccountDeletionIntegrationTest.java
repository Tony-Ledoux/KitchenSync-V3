package be.kitchensync.auth;

import be.kitchensync.auth.domain.Invitation;
import be.kitchensync.auth.domain.InvitationStatus;
import be.kitchensync.auth.repository.InvitationRepository;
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
 * Integratie (Testcontainers, echte Postgres) voor account-verwijdering
 * uit API.md §3, v0.1.20 ({@code DELETE /auth/account}):
 *
 * <ul>
 *   <li>eigenaar van huishoudens met andere leden → {@code 409 CONFLICT}
 *       (eerst overdragen); account en huishouden blijven intact;</li>
 *   <li>eigenaar van huishoudens <b>zonder</b> andere leden → die worden
 *       cascade-verwijderd (zelfde cascade als {@code DELETE /auth/households/{id}});</li>
 *   <li>overige lidmaatschappen (MEMBER) worden beëindigd, de huishoudens
 *       zelf blijven bestaan;</li>
 *   <li>alle refresh-sessies van de user (huishouden + setup) worden ingetrokken
 *       — het account is overal uitgelogd;</li>
 *   <li>het account zelf is verdwenen (login lukt niet meer).</li>
 * </ul>
 *
 * <p>Zelfde infra als {@link HouseholdIntegrationTest} (eigen DB, eigen
 * JWT-key per class; geen gedeelde state tussen tests).
 */
@Testcontainers
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT, properties = {
        "auth.jwt.issuer=kitchensync",
        "auth.jwt.access-token-ttl=PT15M",
        "auth.jwt.refresh-token-ttl=PT1H",
})
class AccountDeletionIntegrationTest {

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
        registry.add("auth.jwt.private-key", AccountDeletionIntegrationTest::privatePem);
    }

    @LocalServerPort
    int port;

    @Autowired
    InvitationRepository invitations;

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

    /** Register + huishouden van de eigenaar. */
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
        // createHousehold retourneert een login-payload — het nieuwe huishouden
        // is de isCurrent=true entry.
        @SuppressWarnings("unchecked")
        List<Map<String, Object>> households = (List<Map<String, Object>>) household.getBody().get("households");
        String householdId = households.stream()
                .filter(h -> Boolean.TRUE.equals(h.get("isCurrent")))
                .map(h -> (String) h.get("householdId"))
                .findFirst()
                .orElseThrow();
        return new SeededOwner(userId, householdId, email);
    }

    private String register(String email) {
        ResponseEntity<Map> registered = rest.postForEntity(url("/auth/register"),
                Map.of("email", email, "password", "wachtwoord123"), Map.class);
        assertThat(registered.getStatusCode()).isEqualTo(HttpStatus.OK);
        return (String) registered.getBody().get("id");
    }

    /** Login-payload ({@code accessToken}, {@code refreshToken}, …) van [email]. */
    private Map<String, Object> login(String email) {
        ResponseEntity<Map> login = rest.postForEntity(url("/auth/login"),
                Map.of("email", email, "password", "wachtwoord123"), Map.class);
        assertThat(login.getStatusCode()).isEqualTo(HttpStatus.OK);
        return login.getBody();
    }

    /**
     * Tweede user in hetzelfde huishouden: register → uitnodiging (door
     * eigenaar) → geauthenticeerde acceptatie (zelfde flow als
     * {@link HouseholdIntegrationTest}). Retour de userId van de nieuwe lid.
     */
    private String addMember(SeededOwner owner, String email) {
        String memberId = register(email);
        inviteExistingMember(owner, email, memberId);
        return memberId;
    }

    /** Een bestaand account uitnodigen in [owner]'s huishouden (uitnodiging → acceptatie). */
    private void inviteExistingMember(SeededOwner owner, String email, String memberId) {
        HttpHeaders ownerHeader = json();
        ownerHeader.set("X-User-Id", owner.userId());
        rest.exchange(
                url("/auth/households/" + owner.householdId() + "/invitations"), HttpMethod.POST,
                new HttpEntity<>(Map.of("email", email, "note", "kom koken"), ownerHeader), Map.class);

        String token = invitationTokenFor(email);

        HttpHeaders memberHeader = json();
        memberHeader.set("X-User-Id", memberId);
        ResponseEntity<Map> accepted = rest.exchange(
                url("/auth/invitations/accept"), HttpMethod.POST,
                new HttpEntity<>(Map.of("token", token), memberHeader), Map.class);
        assertThat(accepted.getStatusCode()).isEqualTo(HttpStatus.OK);
    }

    private HttpHeaders headerOf(String userId) {
        HttpHeaders h = json();
        h.set("X-User-Id", userId);
        return h;
    }

    private String invitationTokenFor(String email) {
        return invitations.findAll().stream()
                .filter(i -> i.getEmail().equals(email) && i.getStatus() == InvitationStatus.PENDING)
                .findFirst().map(Invitation::getToken).orElseThrow();
    }

    // ── Tests ────────────────────────────────────────────────────────

    @Test
    void soleMemberOwnerHouseholdIsCascadeDeletedAndAccountGone() {
        SeededOwner owner = seedOwner();
        Map<String, Object> tokens = login(owner.email());
        String refreshToken = (String) tokens.get("refreshToken");

        // Verwijder het eigen account → 204.
        ResponseEntity<Void> deleted = rest.exchange(
                url("/auth/account"), HttpMethod.DELETE, new HttpEntity<>(headerOf(owner.userId())), Void.class);
        assertThat(deleted.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        // Het (enige) huishouden is cascade-verwijderd.
        ResponseEntity<Map> householdGone = rest.exchange(
                url("/auth/households/" + owner.householdId() + "/members"), HttpMethod.GET,
                new HttpEntity<>(headerOf(owner.userId())), Map.class);
        assertThat(householdGone.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);

        // Het account bestaat niet meer: login faalt.
        ResponseEntity<Map> loginAfter = rest.postForEntity(url("/auth/login"),
                Map.of("email", owner.email(), "password", "wachtwoord123"), Map.class);
        assertThat(loginAfter.getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED);

        // De refresh-sessie is ingetrokken: interne refresh faalt.
        HttpHeaders refreshHeader = json();
        ResponseEntity<Map> refresh = rest.exchange(url("/auth/refresh"), HttpMethod.POST,
                new HttpEntity<>(Map.of(
                        "userId", owner.userId(),
                        "householdId", owner.householdId(),
                        "refreshToken", refreshToken), refreshHeader), Map.class);
        assertThat(refresh.getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED);
    }

    @Test
    void ownerWithOtherMembersIs409AndNothingIsDeleted() {
        SeededOwner owner = seedOwner();
        addMember(owner, uniqueEmail());

        // Eigenaar met nog een ander lid → eerst overdragen (409 CONFLICT).
        ResponseEntity<Map> conflict = rest.exchange(
                url("/auth/account"), HttpMethod.DELETE, new HttpEntity<>(headerOf(owner.userId())), Map.class);
        assertThat(conflict.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
        assertThat(conflict.getBody().get("code")).isEqualTo("CONFLICT");

        // details.households benoemt het betreffende huishouden (naam "Testhuis").
        @SuppressWarnings("unchecked")
        Map<String, Object> details = (Map<String, Object>) conflict.getBody().get("details");
        assertThat(details).isNotNull();
        @SuppressWarnings("unchecked")
        List<String> households = (List<String>) details.get("households");
        assertThat(households).containsExactly("Testhuis");

        // Niets is gewist: het account is er nog (login lukt) en het lidmaatschap
        // van het andere lid is intact.
        ResponseEntity<Map> login = rest.postForEntity(url("/auth/login"),
                Map.of("email", owner.email(), "password", "wachtwoord123"), Map.class);
        assertThat(login.getStatusCode()).isEqualTo(HttpStatus.OK);

        HttpHeaders ownerHeader = headerOf(owner.userId());
        ResponseEntity<Map> members = rest.exchange(
                url("/auth/households/" + owner.householdId() + "/members"), HttpMethod.GET,
                new HttpEntity<>(ownerHeader), Map.class);
        assertThat(members.getStatusCode()).isEqualTo(HttpStatus.OK);
        @SuppressWarnings("unchecked")
        List<Map<String, Object>> list = (List<Map<String, Object>>) members.getBody().get("members");
        assertThat(list).hasSize(2);
    }

    @Test
    void membershipInForeignHouseholdEndsAndAccountGone() {
        // A = eigenaar van huishouden A; B = eigenaar van huishouden B.
        // A is ook MEMBER van B → na account-verwijdering: B blijft bestaan
        // (met alleen B als lid), A's eigen huishouden A is weg, A is weg.
        SeededOwner a = seedOwner();
        SeededOwner b = seedOwner();
        inviteExistingMember(b, a.email(), a.userId()); // A (reeds geregistreerd) wordt lid van B

        Map<String, Object> tokens = login(a.email());
        String refreshToken = (String) tokens.get("refreshToken");

        ResponseEntity<Void> deleted = rest.exchange(
                url("/auth/account"), HttpMethod.DELETE, new HttpEntity<>(headerOf(a.userId())), Void.class);
        assertThat(deleted.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        // A's eigen (enige-lid) huishouden is cascade-verwijderd.
        ResponseEntity<Map> aGone = rest.exchange(
                url("/auth/households/" + a.householdId() + "/members"), HttpMethod.GET,
                new HttpEntity<>(headerOf(a.userId())), Map.class);
        assertThat(aGone.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);

        // B's huishouden bestaat nog, zonder A.
        HttpHeaders bHeader = headerOf(b.userId());
        ResponseEntity<Map> bMembers = rest.exchange(
                url("/auth/households/" + b.householdId() + "/members"), HttpMethod.GET,
                new HttpEntity<>(bHeader), Map.class);
        assertThat(bMembers.getStatusCode()).isEqualTo(HttpStatus.OK);
        @SuppressWarnings("unchecked")
        List<Map<String, Object>> bList = (List<Map<String, Object>>) bMembers.getBody().get("members");
        assertThat(bList).hasSize(1);
        assertThat(bList.get(0).get("email")).isEqualTo(b.email());

        // A is uitgelogd (refresh-sessie ingetrokken) en het account is weg.
        ResponseEntity<Map> refresh = rest.exchange(url("/auth/refresh"), HttpMethod.POST,
                new HttpEntity<>(Map.of(
                        "userId", a.userId(),
                        "householdId", b.householdId(),
                        "refreshToken", refreshToken), json()), Map.class);
        assertThat(refresh.getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED);

        ResponseEntity<Map> login = rest.postForEntity(url("/auth/login"),
                Map.of("email", a.email(), "password", "wachtwoord123"), Map.class);
        assertThat(login.getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED);
    }

    @Test
    void deleteUnknownAccountIs404() {
        ResponseEntity<Map> unknown = rest.exchange(
                url("/auth/account"), HttpMethod.DELETE,
                new HttpEntity<>(headerOf(java.util.UUID.randomUUID().toString())), Map.class);
        assertThat(unknown.getStatusCode()).isEqualTo(HttpStatus.NOT_FOUND);
        assertThat(unknown.getBody().get("code")).isEqualTo("RESOURCE_NOT_FOUND");
    }
}