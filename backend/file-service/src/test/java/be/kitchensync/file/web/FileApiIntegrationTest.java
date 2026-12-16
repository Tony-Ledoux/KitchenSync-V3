package be.kitchensync.file.web;

import be.kitchensync.file.store.InMemoryMediaStore;
import be.kitchensync.file.store.MediaStore;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import io.minio.MinioClient;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Primary;
import org.springframework.core.io.ByteArrayResource;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.http.client.HttpComponentsClientHttpRequestFactory;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.util.MultiValueMap;
import org.springframework.web.client.ResponseErrorHandler;
import org.springframework.web.client.RestTemplate;

import java.util.Map;
import java.util.regex.Pattern;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Endpoints + foutformaat uit API.md §7/§1.1 met een in-memory
 * [MediaStore] (géén echte S3/RustFS):
 *
 * - upload: 200 {ref} · 400 VALIDATION_ERROR · 401 UNAUTHENTICATED ·
 *   413 PAYLOAD_TOO_LARGE · 415 UNSUPPORTED_MEDIA_TYPE
 * - download: 200 stroom · 401 · 404 (tenant-mismatch én niet-bestaand)
 * - delete: 204 · 403 (public, niet-OWNER) · 404
 */
@SpringBootTest(
        webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = {
                // 1 MB limiet voor de 413-test (productie-default: 8 MB).
                "file.max-bytes=1048576",
                // De catalogus-foto-seed zou 30 tegels in dezelfde store leggen
                // en de exacte key-telling hieronder (hasSize(1)) door de
                // kast tillen — dus expliciet uit in deze test.
                "kitchensync.catalog.photos.seed=false",
                // Zelfde reden voor de recept-foto-seed (4 afbeeldingen).
                "kitchensync.recipe.photos.seed=false",
        })
class FileApiIntegrationTest {

    private static final String USER = "11111111-aaaa-4bbb-8ccc-dddddddddddd";
    private static final String HOUSEHOLD = "22222222-1111-4222-8333-444444444444";
    private static final Pattern UUID =
            Pattern.compile("[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}");

    @LocalServerPort
    int port;

    @MockitoBean
    MinioClient minioClient;

    @Autowired
    InMemoryMediaStore store;

    @Autowired
    ObjectMapper mapper;

    RestTemplate rest;

    @TestConfiguration
    static class TestStoreConfig {
        @Bean
        @Primary
        InMemoryMediaStore mediaStore() {
            return new InMemoryMediaStore();
        }
    }

    // ── Upload ──────────────────────────────────────────────────────────

    @Test
    void uploadAvatars_returnsTenantScopedRef() {
        ResponseEntity<String> res = upload("avatars", "photo.jpg", null, jpegBytes(),
                Map.of("X-Household-Id", HOUSEHOLD));

        assertThat(res.getStatusCode().value()).isEqualTo(200);
        JsonNode body = json(res);
        String ref = body.get("ref").asString();
        assertThat(ref).startsWith("files/" + HOUSEHOLD + "/avatars/");
        assertThat(ref).matches("files/" + Pattern.quote(HOUSEHOLD) + "/avatars/" + UUID + ".jpg");
        // Eén object opgeslagen, met de juiste content-type.
        assertThat(store.keys()).hasSize(1);
        String key = store.keys().iterator().next();
        assertThat(store.get(key).orElseThrow().contentType()).isEqualTo("image/jpeg");
    }

    @Test
    void uploadCatalog_returnsPublicRefWithoutHouseholdHeader() {
        Map<String, String> headers = Map.of();
        ResponseEntity<String> res = upload("catalog", "icon.png", "image/png", pngBytes(),
                headers);

        assertThat(res.getStatusCode().value()).isEqualTo(200);
        String ref = json(res).get("ref").asString();
        assertThat(ref).matches("files/public/catalog/" + UUID + ".png");
    }

    @Test
    void uploadRecipeGallery_storesUnderRecipe() {
        ResponseEntity<String> res = uploadWithField(
                "recipes", "photo.jpg", null, jpegBytes(),
                Map.of("X-Household-Id", HOUSEHOLD), "recept-1");

        assertThat(res.getStatusCode().value()).isEqualTo(200);
        String ref = json(res).get("ref").asString();
        assertThat(ref).matches(
                "files/" + Pattern.quote(HOUSEHOLD) + "/recipes/recept-1/" + UUID + ".jpg");
    }

    @Test
    void upload_invalidScope_400Validation() {
        ResponseEntity<String> res = upload("onbekend", "photo.jpg", null, jpegBytes(),
                Map.of("X-Household-Id", HOUSEHOLD));

        assertThat(res.getStatusCode().value()).isEqualTo(400);
        JsonNode body = json(res);
        assertThat(body.get("code").asString()).isEqualTo("VALIDATION_ERROR");
        assertThat(body.get("details").get("scope").isArray()).isTrue();
    }

    @Test
    void upload_recipeIdWithNonRecipeScope_400() {
        ResponseEntity<String> res = uploadWithField(
                "avatars", "photo.jpg", null, jpegBytes(),
                Map.of("X-Household-Id", HOUSEHOLD), "recept-1");

        assertThat(res.getStatusCode().value()).isEqualTo(400);
        assertThat(json(res).get("code").asString()).isEqualTo("VALIDATION_ERROR");
    }

    @Test
    void upload_householdScopeWithoutHouseholdHeader_401() {
        ResponseEntity<String> res = upload("avatars", "photo.jpg", null, jpegBytes(),
                Map.of());

        assertThat(res.getStatusCode().value()).isEqualTo(401);
        assertThat(json(res).get("code").asString()).isEqualTo("UNAUTHENTICATED");
    }

    @Test
    void upload_withoutUserIdHeader_401() {
        ResponseEntity<String> res = uploadNoUser("avatars", "photo.jpg",
                Map.of("X-Household-Id", HOUSEHOLD));

        assertThat(res.getStatusCode().value()).isEqualTo(401);
        assertThat(json(res).get("code").asString()).isEqualTo("UNAUTHENTICATED");
    }

    @Test
    void upload_textFile_415UnsupportedMediaType() {
        ResponseEntity<String> res = upload("avatars", "document.txt", "text/plain",
                "hallo wereld".getBytes(), Map.of("X-Household-Id", HOUSEHOLD));

        assertThat(res.getStatusCode().value()).isEqualTo(415);
        assertThat(json(res).get("code").asString()).isEqualTo("UNSUPPORTED_MEDIA_TYPE");
    }

    @Test
    void upload_tooLarge_413PayloadTooLarge() {
        byte[] big = new byte[2 * 1024 * 1024]; // 2 MB > 1 MB limiet
        ResponseEntity<String> res = upload("avatars", "groot.jpg", "image/jpeg", big,
                Map.of("X-Household-Id", HOUSEHOLD));

        assertThat(res.getStatusCode().value()).isEqualTo(413);
        assertThat(json(res).get("code").asString()).isEqualTo("PAYLOAD_TOO_LARGE");
        assertThat(store.keys()).isEmpty();
    }

    @Test
    void upload_emptyFile_400() {
        ResponseEntity<String> res = upload("avatars", "leeg.jpg", "image/jpeg",
                new byte[0], Map.of("X-Household-Id", HOUSEHOLD));

        assertThat(res.getStatusCode().value()).isEqualTo(400);
        assertThat(json(res).get("code").asString()).isEqualTo("VALIDATION_ERROR");
    }

    @Test
    void upload_contentTypeMetParameterveld_wordtGeaccepteerd() {
        // Client (FormHttpMessageConverter) keurt een ongeldig charset af
        // vóór verzending; met een geldig charset (utf-8) komt het param
        // wel op de wire — en de server mag het strip-ten naar image/jpeg.
        ResponseEntity<String> res = upload("avatars", "photo.jpg",
                "image/jpeg; charset=utf-8", jpegBytes(),
                Map.of("X-Household-Id", HOUSEHOLD));

        assertThat(res.getStatusCode().value()).isEqualTo(200);
    }

    // ── Download ────────────────────────────────────────────────────────

    @Test
    void download_ownTenant_streamsBytes() {
        byte[] payload = jpegBytes();
        store.put(HOUSEHOLD + "/avatars/foto.jpg", payload, "image/jpeg");

        ResponseEntity<byte[]> res = get(HOUSEHOLD + "/avatars/foto.jpg",
                Map.of("X-Household-Id", HOUSEHOLD), byte[].class);

        assertThat(res.getStatusCode().value()).isEqualTo(200);
        assertThat(res.getBody()).isEqualTo(payload);
        assertThat(res.getHeaders().getContentType().toString()).startsWith("image/jpeg");
        assertThat(res.getHeaders().getFirst("Cache-Control")).contains("private");
    }

    @Test
    void download_tenantMismatch_404() {
        store.put(HOUSEHOLD + "/avatars/foto.jpg", jpegBytes(), "image/jpeg");

        ResponseEntity<String> res = get(HOUSEHOLD + "/avatars/foto.jpg",
                Map.of("X-Household-Id", "ander-huishouden"), String.class);

        assertThat(res.getStatusCode().value()).isEqualTo(404);
        assertThat(json(res).get("code").asString()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void download_tenantPathWithoutHouseholdHeader_404() {
        store.put(HOUSEHOLD + "/avatars/foto.jpg", jpegBytes(), "image/jpeg");

        ResponseEntity<String> res = get(HOUSEHOLD + "/avatars/foto.jpg",
                Map.of(), String.class);

        assertThat(res.getStatusCode().value()).isEqualTo(404);
    }

    @Test
    void download_publicPath_withoutHouseholdHeader_ok() {
        byte[] payload = pngBytes();
        store.put("public/catalog/icon.png", payload, "image/png");

        ResponseEntity<byte[]> res = get("public/catalog/icon.png",
                Map.of(), byte[].class);

        assertThat(res.getStatusCode().value()).isEqualTo(200);
        assertThat(res.getHeaders().getFirst("Cache-Control")).contains("public");
    }

    @Test
    void download_notFound_404() {
        ResponseEntity<String> res = get(HOUSEHOLD + "/avatars/niet-er.jpg",
                Map.of("X-Household-Id", HOUSEHOLD), String.class);

        assertThat(res.getStatusCode().value()).isEqualTo(404);
        assertThat(json(res).get("code").asString()).isEqualTo("RESOURCE_NOT_FOUND");
    }

    @Test
    void download_withoutUserId_401() {
        ResponseEntity<String> res = getNoUser(HOUSEHOLD + "/avatars/foto.jpg",
                Map.of("X-Household-Id", HOUSEHOLD));

        assertThat(res.getStatusCode().value()).isEqualTo(401);
    }

    // ── Verwijderen ─────────────────────────────────────────────────────

    @Test
    void delete_ownTenant_204AndGone() {
        store.put(HOUSEHOLD + "/avatars/foto.jpg", jpegBytes(), "image/jpeg");

        ResponseEntity<String> res = delete(HOUSEHOLD + "/avatars/foto.jpg",
                Map.of("X-Household-Id", HOUSEHOLD));

        assertThat(res.getStatusCode().value()).isEqualTo(204);
        assertThat(store.get(HOUSEHOLD + "/avatars/foto.jpg")).isEmpty();
    }

    @Test
    void delete_tenantMismatch_404() {
        store.put(HOUSEHOLD + "/avatars/foto.jpg", jpegBytes(), "image/jpeg");

        ResponseEntity<String> res = delete(HOUSEHOLD + "/avatars/foto.jpg",
                Map.of("X-Household-Id", "ander-huishouden"));

        assertThat(res.getStatusCode().value()).isEqualTo(404);
        // Nog steeds aanwezig voor de eigenaar.
        assertThat(store.get(HOUSEHOLD + "/avatars/foto.jpg")).isPresent();
    }

    @Test
    void delete_notFound_404() {
        ResponseEntity<String> res = delete(HOUSEHOLD + "/avatars/none.jpg",
                Map.of("X-Household-Id", HOUSEHOLD));

        assertThat(res.getStatusCode().value()).isEqualTo(404);
    }

    @Test
    void delete_publicNonOwner_403() {
        store.put("public/catalog/icon.png", pngBytes(), "image/png");

        ResponseEntity<String> res = delete("public/catalog/icon.png",
                Map.of("X-Household-Id", HOUSEHOLD, "X-Household-Role", "MEMBER"));

        assertThat(res.getStatusCode().value()).isEqualTo(403);
        assertThat(json(res).get("code").asString()).isEqualTo("FORBIDDEN");
        assertThat(store.get("public/catalog/icon.png")).isPresent();
    }

    @Test
    void delete_publicOwner_204() {
        store.put("public/catalog/icon.png", pngBytes(), "image/png");

        ResponseEntity<String> res = delete("public/catalog/icon.png",
                Map.of("X-Household-Id", HOUSEHOLD, "X-Household-Role", "OWNER"));

        assertThat(res.getStatusCode().value()).isEqualTo(204);
        assertThat(store.get("public/catalog/icon.png")).isEmpty();
    }

    // ── Helpers ─────────────────────────────────────────────────────────

    private ResponseEntity<String> upload(String scope, String filename,
            String contentType, byte[] bytes, Map<String, String> extraHeaders) {
        return uploadWithField(scope, filename, contentType, bytes, extraHeaders, null);
    }

    private ResponseEntity<String> uploadWithField(String scope, String filename,
            String contentType, byte[] bytes, Map<String, String> extraHeaders,
            String recipeId) {
        HttpHeaders partHeaders = new HttpHeaders();
        if (contentType != null) {
            // Raw header: `MediaType.parseMediaType` keurt onbekende
            // charset-waarden af, maar voor het draadformaat mag alles
            // wat de server zelf normaliseert (of afkeurt met 415).
            partHeaders.set(HttpHeaders.CONTENT_TYPE, contentType);
        }
        ByteArrayResource file = new ByteArrayResource(bytes) {
            @Override
            public String getFilename() {
                return filename;
            }
        };

        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.MULTIPART_FORM_DATA);
        headers.set("X-User-Id", USER);
        extraHeaders.forEach(headers::set);

        MultiValueMap<String, HttpEntity<?>> body = new LinkedMultiValueMap<>();
        body.add("file", new HttpEntity<>(file, partHeaders));
        body.add("scope", new HttpEntity<>(scope, new HttpHeaders()));
        if (recipeId != null) {
            body.add("recipeId", new HttpEntity<>(recipeId, new HttpHeaders()));
        }

        return rest.exchange(url("/files"), HttpMethod.POST,
                new HttpEntity<>(body, headers), String.class);
    }

    private ResponseEntity<String> uploadNoUser(String scope, String filename,
            Map<String, String> extraHeaders) {
        HttpHeaders partHeaders = new HttpHeaders();
        partHeaders.setContentType(MediaType.IMAGE_JPEG);
        ByteArrayResource file = new ByteArrayResource(jpegBytes()) {
            @Override
            public String getFilename() {
                return filename;
            }
        };

        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.MULTIPART_FORM_DATA);
        // géén X-User-Id
        extraHeaders.forEach(headers::set);

        MultiValueMap<String, HttpEntity<?>> body = new LinkedMultiValueMap<>();
        body.add("file", new HttpEntity<>(file, partHeaders));
        body.add("scope", new HttpEntity<>(scope, new HttpHeaders()));

        return rest.exchange(url("/files"), HttpMethod.POST,
                new HttpEntity<>(body, headers), String.class);
    }

    private <T> ResponseEntity<T> get(String path, Map<String, String> headers,
            Class<T> type) {
        HttpHeaders h = new HttpHeaders();
        h.set("X-User-Id", USER);
        headers.forEach(h::set);
        return rest.exchange(url("/files/" + path), HttpMethod.GET,
                new HttpEntity<>(h), type);
    }

    private ResponseEntity<String> getNoUser(String path, Map<String, String> headers) {
        HttpHeaders h = new HttpHeaders();
        // géén X-User-Id
        headers.forEach(h::set);
        return rest.exchange(url("/files/" + path), HttpMethod.GET,
                new HttpEntity<>(h), String.class);
    }

    private ResponseEntity<String> delete(String path, Map<String, String> headers) {
        HttpHeaders h = new HttpHeaders();
        h.set("X-User-Id", USER);
        headers.forEach(h::set);
        return rest.exchange(url("/files/" + path), HttpMethod.DELETE,
                new HttpEntity<>(h), String.class);
    }

    private String url(String path) {
        return "http://localhost:" + port + path;
    }

    private JsonNode json(ResponseEntity<String> res) {
        try {
            return mapper.readTree(res.getBody() == null ? "{}" : res.getBody());
        } catch (Exception e) {
            throw new AssertionError("Geen geldig JSON-antwoord: " + res.getBody(), e);
        }
    }

    /** Kleine pseudo-JPEG (inhoud is voor de store onbelangrijk). */
    private static byte[] jpegBytes() {
        return new byte[] {(byte) 0xFF, (byte) 0xD8, (byte) 0xFF, 0x00, 0x10, 0x42};
    }

    private static byte[] pngBytes() {
        return new byte[] {(byte) 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A};
    }

    @org.junit.jupiter.api.BeforeEach
    void setUp() {
        // Apache HttpClient 5: de standaard SimpleClientHttpRequestFactory
        // (HttpURLConnection) heeft een JDK-quirk — met
        // setChunkedStreamingMode (multipart) leest het géén error-body
        // bij 401-responses. Zie de httpclient5-test-afhankelijkheid.
        this.rest = new RestTemplate(new HttpComponentsClientHttpRequestFactory());
        this.rest.setErrorHandler(new ResponseErrorHandler() {
            @Override
            public boolean hasError(org.springframework.http.client.ClientHttpResponse response) {
                return false; // ook 4xx/5xx's als data teruglezen (foutformat-check)
            }
        });
        store.keys().clear();
    }
}
