package be.kitchensync.auth;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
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
 * Integratie (Testcontainers, echte Postgres) over de auth-flow uit API.md §2/§3:
 * register → huishouden → login → me → refresh-rotatie → reuse-detectie → logout.
 *
 * <p>De X-User-Id/X-Household-Id headers stellen de gateway na: in productie
 * zet de gateway ze uit de JWT-claims; hier kennen we de waarden uit de test-setup.
 */
@Testcontainers
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT, properties = {
        "auth.jwt.issuer=kitchensync",
        "auth.jwt.access-token-ttl=PT15M",
        "auth.jwt.refresh-token-ttl=PT1H",
})
class AuthFlowIntegrationTest {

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
        registry.add("auth.jwt.private-key", AuthFlowIntegrationTest::privatePem);
    }

    @LocalServerPort
    int port;

    RestTemplate rest;

    @BeforeEach
    void setUp() {
        // httpclient5 (niet HttpURLConnection): ondersteunt PATCH en custom methods.
        this.rest = new RestTemplate(
                new org.springframework.http.client.HttpComponentsClientHttpRequestFactory());
        // Foutstatussen (4xx/5xx) als resultaat teruggeven i.p.v. exception gooien —
        // de tests asserten op status + error-body.
        this.rest.setErrorHandler(new org.springframework.web.client.ResponseErrorHandler() {
            @Override
            public boolean hasError(org.springframework.http.client.ClientHttpResponse response) {
                return false;
            }
            // handleError(default) opzettelijk onimplementeerd: status wordt in de test zelf geassert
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

    private String uniqueEmail() {
        return "user-" + System.nanoTime() + "@voorbeeld.be";
    }

    // ── Setup-helpers ────────────────────────────────────────────────

    /** Register + huishouden + login; retour de id's en token-pair van een verse user. */
    private record SeededUser(String userId, String householdId, String email,
                              String accessToken, String refreshToken) {
    }

    private SeededUser seedUser() {
        String email = uniqueEmail();
        String password = "wachtwoord123";

        ResponseEntity<Map> registered = rest.postForEntity(url("/auth/register"),
                Map.of("email", email, "password", password), Map.class);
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

        ResponseEntity<Map> login = rest.postForEntity(url("/auth/login"),
                Map.of("email", email, "password", password), Map.class);
        assertThat(login.getStatusCode()).isEqualTo(HttpStatus.OK);

        return new SeededUser(userId, householdId, email,
                (String) login.getBody().get("accessToken"),
                (String) login.getBody().get("refreshToken"));
    }

    private static HttpHeaders json() {
        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.APPLICATION_JSON);
        return headers;
    }

    // ── Tests ────────────────────────────────────────────────────────

    @Test
    void registerLoginMe() {
        SeededUser user = seedUser();

        HttpHeaders meHeaders = new HttpHeaders();
        meHeaders.set("X-User-Id", user.userId());
        ResponseEntity<Map> me = rest.exchange(url("/auth/me"), HttpMethod.GET, new HttpEntity<>(meHeaders), Map.class);
        assertThat(me.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(me.getBody().get("email")).isEqualTo(user.email());
        assertThat(me.getBody().get("id")).isEqualTo(user.userId());
    }

    @Test
    @SuppressWarnings("unchecked")
    void loginWithoutHouseholdsReturnsSetupSession() {
        String email = uniqueEmail();
        rest.postForEntity(url("/auth/register"), Map.of("email", email, "password", "wachtwoord123"), Map.class);

        // v0.1.3: geen 409 meer — login levert een setup-sessie (tokens + lege households[]).
        ResponseEntity<Map> login = rest.postForEntity(url("/auth/login"),
                Map.of("email", email, "password", "wachtwoord123"), Map.class);
        assertThat(login.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat((String) login.getBody().get("accessToken")).isNotBlank();
        assertThat((String) login.getBody().get("refreshToken")).isNotBlank();
        List<Map<String, Object>> households = (List<Map<String, Object>>) login.getBody().get("households");
        assertThat(households).isEmpty();
        String userId = (String) ((Map<String, Object>) login.getBody().get("user")).get("id");

        // Setup-context: GET /auth/households zonder X-Household-Id → 200 + leeg (geen 404).
        HttpHeaders userHeader = json();
        userHeader.set("X-User-Id", userId);
        ResponseEntity<List> listed = rest.exchange(url("/auth/households"), HttpMethod.GET,
                new HttpEntity<>(userHeader), List.class);
        assertThat(listed.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(listed.getBody()).isEmpty();

        // Setup-context: huishouden aanmaken → login-payload, tokens voor het NIEUWE huishouden.
        ResponseEntity<Map> created = rest.exchange(url("/auth/households"), HttpMethod.POST,
                new HttpEntity<>(Map.of("name", "NieuwHuis"), userHeader), Map.class);
        assertThat(created.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat((String) created.getBody().get("accessToken")).isNotBlank();
        List<Map<String, Object>> createdHouseholds =
                (List<Map<String, Object>>) created.getBody().get("households");
        assertThat(createdHouseholds).hasSize(1);
        assertThat(createdHouseholds.get(0).get("isCurrent")).isEqualTo(true);
    }

    @Test
    @SuppressWarnings("unchecked")
    void loginWithMultipleHouseholdsReturnsSetupSessionThenSwitchBinds() {
        // User met twee huishoudens.
        String email = uniqueEmail();
        rest.postForEntity(url("/auth/register"), Map.of("email", email, "password", "wachtwoord123"), Map.class);
        ResponseEntity<Map> firstLogin = rest.postForEntity(url("/auth/login"),
                Map.of("email", email, "password", "wachtwoord123"), Map.class);
        assertThat(firstLogin.getStatusCode()).isEqualTo(HttpStatus.OK);
        String userId = (String) ((Map<String, Object>) firstLogin.getBody().get("user")).get("id");

        HttpHeaders userHeader = json();
        userHeader.set("X-User-Id", userId);
        rest.exchange(url("/auth/households"), HttpMethod.POST,
                new HttpEntity<>(Map.of("name", "HuisA"), userHeader), Map.class);
        rest.exchange(url("/auth/households"), HttpMethod.POST,
                new HttpEntity<>(Map.of("name", "HuisB"), userHeader), Map.class);

        // Login met 2 huishoudens → setup-sessie: alle isCurrent=false.
        ResponseEntity<Map> login = rest.postForEntity(url("/auth/login"),
                Map.of("email", email, "password", "wachtwoord123"), Map.class);
        assertThat(login.getStatusCode()).isEqualTo(HttpStatus.OK);
        List<Map<String, Object>> households = (List<Map<String, Object>>) login.getBody().get("households");
        assertThat(households).hasSize(2);
        assertThat(households).noneSatisfy(h ->
                assertThat(h.get("isCurrent")).isEqualTo(true));
        String targetId = (String) households.get(0).get("householdId");

        // Kiezen (switch) → huishoudensgebonden sessie met isCurrent=true op de keuze.
        ResponseEntity<Map> switched = rest.exchange(url("/auth/switch"), HttpMethod.POST,
                new HttpEntity<>(Map.of("householdId", targetId), userHeader), Map.class);
        assertThat(switched.getStatusCode()).isEqualTo(HttpStatus.OK);
        List<Map<String, Object>> switchedHouseholds =
                (List<Map<String, Object>>) switched.getBody().get("households");
        assertThat(switchedHouseholds).anySatisfy(h -> {
            assertThat(h.get("householdId")).isEqualTo(targetId);
            assertThat(h.get("isCurrent")).isEqualTo(true);
        });
    }

    @Test
    void duplicateEmailIs409() {
        String email = uniqueEmail();
        rest.postForEntity(url("/auth/register"), Map.of("email", email, "password", "wachtwoord123"), Map.class);

        ResponseEntity<Map> dup = rest.postForEntity(url("/auth/register"),
                Map.of("email", email, "password", "wachtwoord123"), Map.class);
        assertThat(dup.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
        assertThat(dup.getBody().get("code")).isEqualTo("CONFLICT");
    }

    @Test
    void wrongPasswordIs401() {
        String email = uniqueEmail();
        rest.postForEntity(url("/auth/register"), Map.of("email", email, "password", "wachtwoord123"), Map.class);

        ResponseEntity<Map> bad = rest.postForEntity(url("/auth/login"),
                Map.of("email", email, "password", "verkeerdWachtwoord99"), Map.class);
        assertThat(bad.getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED);
        assertThat(bad.getBody().get("code")).isEqualTo("UNAUTHENTICATED");
    }

    @Test
    void invalidEmailShapeIs400WithDetails() {
        ResponseEntity<Map> bad = rest.postForEntity(url("/auth/register"),
                Map.of("email", "niet-geen-email", "password", "wachtwoord123"), Map.class);
        assertThat(bad.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(bad.getBody().get("code")).isEqualTo("VALIDATION_ERROR");
        assertThat(bad.getBody().get("details")).isInstanceOf(Map.class);
    }

    @Test
    void refreshRotatesAndReuseDetectieInvalidatesAllSessions() {
        SeededUser user = seedUser();

        HttpHeaders refreshHeaders = json();
        refreshHeaders.set("X-User-Id", user.userId());
        Map<String, String> refreshBody = Map.of(
                "userId", user.userId(),
                "householdId", user.householdId(),
                "refreshToken", user.refreshToken());

        // 1. Refresh → nieuw paar (oude refresh is nu "replaced")
        ResponseEntity<Map> rotated = rest.exchange(url("/auth/refresh"), HttpMethod.POST,
                new HttpEntity<>(refreshBody, refreshHeaders), Map.class);
        assertThat(rotated.getStatusCode()).isEqualTo(HttpStatus.OK);
        String refresh2 = (String) rotated.getBody().get("refreshToken");
        assertThat(refresh2).isNotEqualTo(user.refreshToken());

        // 2. Reuse van de AL-ROTEREDE token → 401 SESSION_COMPROMISED
        ResponseEntity<Map> reuse = rest.exchange(url("/auth/refresh"), HttpMethod.POST,
                new HttpEntity<>(refreshBody, refreshHeaders), Map.class);
        assertThat(reuse.getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED);
        assertThat(reuse.getBody().get("code")).isEqualTo("SESSION_COMPROMISED");

        // 3. De nieuwe token is door de reuse-detectie ook ingetroken
        ResponseEntity<Map> gone = rest.exchange(url("/auth/refresh"), HttpMethod.POST,
                new HttpEntity<>(Map.of(
                        "userId", user.userId(),
                        "householdId", user.householdId(),
                        "refreshToken", refresh2), refreshHeaders), Map.class);
        assertThat(gone.getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED);
    }

    @Test
    void logoutInvalidatesRefreshSession() {
        SeededUser user = seedUser();

        HttpHeaders logoutHeaders = new HttpHeaders();
        logoutHeaders.set("X-User-Id", user.userId());
        logoutHeaders.set("X-Household-Id", user.householdId());
        ResponseEntity<Void> logout = rest.exchange(url("/auth/logout"), HttpMethod.POST,
                new HttpEntity<>(logoutHeaders), Void.class);
        assertThat(logout.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        // Refresh met de (nu ingetroken) token → 401
        HttpHeaders refreshHeaders = json();
        refreshHeaders.set("X-User-Id", user.userId());
        ResponseEntity<Map> afterLogout = rest.exchange(url("/auth/refresh"), HttpMethod.POST,
                new HttpEntity<>(Map.of(
                        "userId", user.userId(),
                        "householdId", user.householdId(),
                        "refreshToken", user.refreshToken()), refreshHeaders), Map.class);
        assertThat(afterLogout.getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED);
    }

    @Test
    void patchMeUpdatesNameAndAllergens() {
        SeededUser user = seedUser();

        HttpHeaders patchHeaders = json();
        patchHeaders.set("X-User-Id", user.userId());
        List<String> allergens = List.of("gluten", "melk");

        ResponseEntity<Map> patched = rest.exchange(url("/auth/me"), HttpMethod.PATCH,
                new HttpEntity<>(Map.of("name", "Tony", "allergens", allergens), patchHeaders), Map.class);
        assertThat(patched.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(patched.getBody().get("name")).isEqualTo("Tony");
        assertThat((List<?>) patched.getBody().get("allergens")).hasSize(2);
    }

    @Test
    void patchMeSetsClearsAndNormalizesAvoidProducts() {
        SeededUser user = seedUser();

        HttpHeaders headers = json();
        headers.set("X-User-Id", user.userId());

        // 1. Instellen: product-ids (onder andere een met omringende
        //    whitespace — die wordt ge-trimmed) → 200, terug in GET /auth/me.
        ResponseEntity<Map> set = rest.exchange(url("/auth/me"), HttpMethod.PATCH,
                new HttpEntity<>(Map.of(
                        "avoidProducts", List.of("prod-kaas", " prod-melk ")), headers), Map.class);
        assertThat(set.getStatusCode()).isEqualTo(HttpStatus.OK);
        // @SuppressWarnings: JSON-lijst → List<String> (waarden zijn strings).
        @SuppressWarnings("unchecked") List<String> saved = (List<String>) set.getBody().get("avoidProducts");
        assertThat(saved).containsExactly("prod-kaas", "prod-melk");
        ResponseEntity<Map> me = rest.exchange(url("/auth/me"), HttpMethod.GET,
                new HttpEntity<>(headers), Map.class);
        @SuppressWarnings("unchecked") List<String> reloaded = (List<String>) me.getBody().get("avoidProducts");
        assertThat(reloaded).containsExactly("prod-kaas", "prod-melk");

        // 2. Wissen (leeg = clear, zelfde conventie als allergens/birthDate)
        ResponseEntity<Map> clear = rest.exchange(url("/auth/me"), HttpMethod.PATCH,
                new HttpEntity<>(Map.of("avoidProducts", List.of()), headers), Map.class);
        assertThat(clear.getStatusCode()).isEqualTo(HttpStatus.OK);
        @SuppressWarnings("unchecked") List<String> cleared = (List<String>) clear.getBody().get("avoidProducts");
        assertThat(cleared).isEmpty();

        // 3. `null`/afwezig = ongewijzigd: opnieuw instellen, dan een
        //    patch ZONDER het veld → de lijst blijft staan.
        rest.exchange(url("/auth/me"), HttpMethod.PATCH,
                new HttpEntity<>(Map.of("avoidProducts", List.of("prod-rijst")), headers), Map.class);
        ResponseEntity<Map> untouched = rest.exchange(url("/auth/me"), HttpMethod.PATCH,
                new HttpEntity<>(Map.of("name", "Tony"), headers), Map.class);
        @SuppressWarnings("unchecked") List<String> untouchedList = (List<String>) untouched.getBody().get("avoidProducts");
        assertThat(untouchedList).containsExactly("prod-rijst");
    }

    @Test
    void patchMeSetClearsAndRejectsInvalidBirthDate() {
        SeededUser user = seedUser();
        HttpHeaders headers = json();
        headers.set("X-User-Id", user.userId());

        // 1. Instellen → 200, datum komt terug in GET /auth/me
        ResponseEntity<Map> set = rest.exchange(url("/auth/me"), HttpMethod.PATCH,
                new HttpEntity<>(Map.of("birthDate", "1987-03-15"), headers), Map.class);
        assertThat(set.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(set.getBody().get("birthDate")).isEqualTo("1987-03-15");
        ResponseEntity<Map> me = rest.exchange(url("/auth/me"), HttpMethod.GET,
                new HttpEntity<>(headers), Map.class);
        assertThat(me.getBody().get("birthDate")).isEqualTo("1987-03-15");

        // 2. Wissen (leeg = clear, zelfde conventie als name/avatarRef) → null
        ResponseEntity<Map> clear = rest.exchange(url("/auth/me"), HttpMethod.PATCH,
                new HttpEntity<>(Map.of("birthDate", ""), headers), Map.class);
        assertThat(clear.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(clear.getBody().get("birthDate")).isNull();

        // 3. Onjuiste datum → 400 VALIDATION_ERROR, waarde blijft ongewijzigd
        ResponseEntity<Map> bad = rest.exchange(url("/auth/me"), HttpMethod.PATCH,
                new HttpEntity<>(Map.of("birthDate", "15-03-1987"), headers), Map.class);
        assertThat(bad.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(bad.getBody().get("code")).isEqualTo("VALIDATION_ERROR");
        ResponseEntity<Map> unchanged = rest.exchange(url("/auth/me"), HttpMethod.GET,
                new HttpEntity<>(headers), Map.class);
        assertThat(unchanged.getBody().get("birthDate")).isNull();
    }

    @Test
    void changePasswordThenLoginWithNewPassword() {
        SeededUser user = seedUser();

        HttpHeaders headers = json();
        headers.set("X-User-Id", user.userId());
        ResponseEntity<Void> changed = rest.exchange(url("/auth/me/password"), HttpMethod.POST,
                new HttpEntity<>(Map.of("oldPassword", "wachtwoord123", "newPassword", "nieuwwachtwoord77"), headers), Void.class);
        assertThat(changed.getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        // Oude wachtwoord is dood → 401
        ResponseEntity<Map> old = rest.postForEntity(url("/auth/login"),
                Map.of("email", user.email(), "password", "wachtwoord123"), Map.class);
        assertThat(old.getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED);

        // Nieuwe werkt → 200
        ResponseEntity<Map> fresh = rest.postForEntity(url("/auth/login"),
                Map.of("email", user.email(), "password", "nieuwwachtwoord77"), Map.class);
        assertThat(fresh.getStatusCode()).isEqualTo(HttpStatus.OK);
    }

    @Test
    void changePasswordRejectsIdenticalNewPassword() {
        SeededUser user = seedUser();

        HttpHeaders headers = json();
        headers.set("X-User-Id", user.userId());
        // API.md §3: nieuw = oud (zinloze wijziging) → 400 VALIDATION_ERROR.
        ResponseEntity<Map> rejected = rest.exchange(url("/auth/me/password"), HttpMethod.POST,
                new HttpEntity<>(Map.of("oldPassword", "wachtwoord123", "newPassword", "wachtwoord123"), headers), Map.class);
        assertThat(rejected.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(rejected.getBody().get("code")).isEqualTo("VALIDATION_ERROR");

        // Oorspronkelijk wachtwoord is nog altijd actief → 200.
        ResponseEntity<Map> login = rest.postForEntity(url("/auth/login"),
                Map.of("email", user.email(), "password", "wachtwoord123"), Map.class);
        assertThat(login.getStatusCode()).isEqualTo(HttpStatus.OK);
    }

    @Test
    void switchHouseholdIssuesNewTokensForThatHousehold() {
        SeededUser user = seedUser();

        // Tweede huishouden
        HttpHeaders userHeader = json();
        userHeader.set("X-User-Id", user.userId());
        ResponseEntity<Map> second = rest.exchange(url("/auth/households"), HttpMethod.POST,
                new HttpEntity<>(Map.of("name", "TweedeHuis"), userHeader), Map.class);
        @SuppressWarnings("unchecked")
        List<Map<String, Object>> secondHouseholds =
                (List<Map<String, Object>>) second.getBody().get("households");
        // Nieuwe entry = de isCurrent=true (lijst is oud→nieuw gesorteerd).
        String secondHouseholdId = secondHouseholds.stream()
                .filter(h -> Boolean.TRUE.equals(h.get("isCurrent")))
                .map(h -> (String) h.get("householdId"))
                .findFirst()
                .orElseThrow();

        // Switch (header = huidig huishouden, zoals de gateway het stuurt)
        HttpHeaders switchHeaders = json();
        switchHeaders.set("X-User-Id", user.userId());
        switchHeaders.set("X-Household-Id", user.householdId());
        ResponseEntity<Map> switched = rest.exchange(url("/auth/switch"), HttpMethod.POST,
                new HttpEntity<>(Map.of("householdId", secondHouseholdId), switchHeaders), Map.class);
        assertThat(switched.getStatusCode()).isEqualTo(HttpStatus.OK);

        @SuppressWarnings("unchecked")
        List<Map<String, Object>> households = (List<Map<String, Object>>) switched.getBody().get("households");
        assertThat(households).hasSize(2);
        assertThat(households).anySatisfy(h -> {
            assertThat(h.get("householdId")).isEqualTo(secondHouseholdId);
            assertThat(h.get("isCurrent")).isEqualTo(true);
        });
    }

    @Test
    void householdsListsAllWithCurrentFlag() {
        SeededUser user = seedUser();

        HttpHeaders userHeader = json();
        userHeader.set("X-User-Id", user.userId());
        rest.exchange(url("/auth/households"), HttpMethod.POST,
                new HttpEntity<>(Map.of("name", "Huis2"), userHeader), Map.class);

        HttpHeaders listHeaders = new HttpHeaders();
        listHeaders.set("X-User-Id", user.userId());
        listHeaders.set("X-Household-Id", user.householdId());
        ResponseEntity<List> listed = rest.exchange(url("/auth/households"), HttpMethod.GET,
                new HttpEntity<>(listHeaders), List.class);
        assertThat(listed.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(listed.getBody()).hasSize(2);
    }
}
