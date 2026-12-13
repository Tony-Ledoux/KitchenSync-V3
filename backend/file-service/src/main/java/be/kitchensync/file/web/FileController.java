package be.kitchensync.file.web;

import be.kitchensync.file.config.FileProperties;
import be.kitchensync.file.domain.FilePaths;
import be.kitchensync.file.domain.FileScope;
import be.kitchensync.file.store.MediaStore;
import be.kitchensync.file.web.dto.UploadResponse;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.core.io.InputStreamResource;
import org.springframework.http.CacheControl;
import org.springframework.http.ContentDisposition;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

import static java.util.Map.entry;

/**
 * Mediaopslag (API.md §7) op RustFS (S3-compatibel):
 *
 * <ul>
 *   <li>{@code POST /files} — multipart upload ({@code file} + {@code scope}
 *       + {@code recipeId?}) → {@code {ref: "files/{path}"}};</li>
 *   <li>{@code GET /files/{path...}} — bestand stroomen (tenant-check);</li>
 *   <li>{@code DELETE /files/{path...}} — verwijderen (tenant-check).</li>
 * </ul>
 *
 * <p>Tenancy (API.md §2.3): tenant-context komt <b>uitsluitend</b> uit de
 * gateway-headers ({@code X-User-Id}, {@code X-Household-Id},
 * {@code X-Household-Role}) — nooit uit de body. Buiten-jouw-tenant =
 * <b>404</b> (niet 403, anti-lek).
 */
@RestController
@RequestMapping("/files")
public class FileController {

    private static final Set<String> ALLOWED_CONTENT_TYPES = Set.of(
            MediaType.IMAGE_JPEG_VALUE, MediaType.IMAGE_PNG_VALUE);

    private static final Map<String, String> EXTENSION_BY_CONTENT_TYPE =
            Map.ofEntries(
                    entry(MediaType.IMAGE_JPEG_VALUE, "jpg"),
                    entry(MediaType.IMAGE_PNG_VALUE, "png"));

    private final MediaStore store;
    private final FileProperties props;

    public FileController(MediaStore store, FileProperties props) {
        this.store = store;
        this.props = props;
    }

    // ── Upload ──────────────────────────────────────────────────────────

    /**
     * Multipart upload (API.md §7): {@code file} + {@code scope}
     * ({@code recipes|products|avatars|catalog}) + {@code recipeId?}
     * (galerij). → {@code {ref: "files/{path}"}}.
     */
    @PostMapping
    public ResponseEntity<UploadResponse> upload(
            @RequestParam("file") MultipartFile file,
            @RequestParam("scope") String scopeRaw,
            @RequestParam(value = "recipeId", required = false) String recipeId,
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader(value = "X-Household-Id", required = false) String householdId) {

        FileScope scope = FileScope.parse(scopeRaw);
        if (scope == null) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "De invoer is onvolledig of ongeldig.",
                    Map.of("scope", List.of("Moet een van zijn: recipes, products, avatars, catalog.")));
        }

        String cleanRecipeId = recipeId == null || recipeId.isBlank() ? null : recipeId.trim();
        if (cleanRecipeId != null && scope != FileScope.recipes) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "De invoer is onvolledig of ongeldig.",
                    Map.of("recipeId", List.of("Alleen zinvol voor scope 'recipes'.")));
        }

        if (!scope.isPublic() && (householdId == null || householdId.isBlank())) {
            // Setup-sessie: géén huishouden-claims (API.md §2.1).
            throw new ApiException(401, "UNAUTHENTICATED",
                    "Geen geldige sessie. Log opnieuw in.");
        }

        if (file == null || file.isEmpty()) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "De invoer is onvolledig of ongeldig.",
                    Map.of("file", List.of("is verplicht.")));
        }

        String contentType = normalizeContentType(file.getContentType());
        if (contentType == null || !ALLOWED_CONTENT_TYPES.contains(contentType)) {
            throw new ApiException(415, "UNSUPPORTED_MEDIA_TYPE",
                    "Alleen JPEG- en PNG-afbeeldingen zijn toegestaan.");
        }

        long size = file.getSize();
        if (size > props.maxBytes()) {
            throw new ApiException(413, "PAYLOAD_TOO_LARGE",
                    "Het bestand is groter dan " + (props.maxBytes() / (1024 * 1024)) + " MB.");
        }

        byte[] bytes;
        try {
            bytes = file.getBytes();
        } catch (IOException e) {
            throw new ApiException(500, "INTERNAL",
                    "Er ging iets onverwachts mis. Probeer het later opnieuw.");
        }

        String objectId = UUID.randomUUID().toString();
        String key = FilePaths.uploadKey(scope, householdId, cleanRecipeId,
                objectId, EXTENSION_BY_CONTENT_TYPE.get(contentType));
        store.put(key, bytes, contentType);
        return ResponseEntity.ok(new UploadResponse(FilePaths.URL_PREFIX + key));
    }

    // ── Download ────────────────────────────────────────────────────────

    /**
     * Stroomt het bestand (API.md §7). Tenant-check: het eerste
     * padsegment moet met {@code X-Household-Id} matchen; anders 404
     * (anti-lek, API.md §2.3).
     */
    @GetMapping("/**")
    public ResponseEntity<InputStreamResource> download(
            HttpServletRequest request,
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader(value = "X-Household-Id", required = false) String householdId) {

        List<String> segments = pathSegments(request);
        if (segments == null) {
            throw new ApiException(404, "RESOURCE_NOT_FOUND", "Er is geen bestand met dit pad.");
        }
        if (!FilePaths.isPublic(segments) && !FilePaths.tenantMatches(segments, householdId)) {
            // Buiten-jouw-tenant (of géén tenant) = 404, nooit 403 (API.md §2.3).
            throw new ApiException(404, "RESOURCE_NOT_FOUND", "Er is geen bestand met dit pad.");
        }

        String key = String.join("/", segments);
        MediaStore.StoredObject obj = store.get(key).orElse(null);
        if (obj == null) {
            throw new ApiException(404, "RESOURCE_NOT_FOUND", "Er is geen bestand met dit pad.");
        }

        String filename = segments.get(segments.size() - 1);
        CacheControl cache = FilePaths.isPublic(segments)
                ? CacheControl.maxAge(Duration.ofDays(1)).cachePublic()
                : CacheControl.maxAge(Duration.ofHours(1)).cachePrivate();

        return ResponseEntity.ok()
                .contentType(MediaType.parseMediaType(obj.contentType()))
                .contentLength(obj.size())
                .header(HttpHeaders.CACHE_CONTROL, cache.getHeaderValue())
                .header(HttpHeaders.CONTENT_DISPOSITION,
                        ContentDisposition.inline()
                                .filename(filename, StandardCharsets.UTF_8)
                                .toString())
                .body(new InputStreamResource(obj.stream()));
    }

    // ── Verwijderen ─────────────────────────────────────────────────────

    /**
     * Verwijderen (API.md §7): eigen tenant, of voor {@code public/…}
     * paden alleen een {@code OWNER} (de service slaat géén metadata op,
     * dus "public-eigenaar" = de beheerder van het huishouden dat de
     * upload heeft uitgevoerd).
     */
    @DeleteMapping("/**")
    public ResponseEntity<Void> delete(
            HttpServletRequest request,
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader(value = "X-Household-Id", required = false) String householdId,
            @RequestHeader(value = "X-Household-Role", required = false) String role) {

        List<String> segments = pathSegments(request);
        if (segments == null) {
            throw new ApiException(404, "RESOURCE_NOT_FOUND", "Er is geen bestand met dit pad.");
        }

        if (FilePaths.isPublic(segments)) {
            if (role == null || !"OWNER".equalsIgnoreCase(role)) {
                throw new ApiException(403, "FORBIDDEN",
                        "Je hebt geen recht om dit bestand te verwijderen.");
            }
        } else if (!FilePaths.tenantMatches(segments, householdId)) {
            // Buiten-jouw-tenant (of géén tenant) = 404, nooit 403 (API.md §2.3).
            throw new ApiException(404, "RESOURCE_NOT_FOUND", "Er is geen bestand met dit pad.");
        }

        if (!store.delete(String.join("/", segments))) {
            throw new ApiException(404, "RESOURCE_NOT_FOUND", "Er is geen bestand met dit pad.");
        }
        return ResponseEntity.noContent().build();
    }

    // ── Helpers ─────────────────────────────────────────────────────────

    /**
     * De padsegmenten ná {@code /files/}. De {@code /**}-mapping levert
     * ze niet als parameter, dus we lezen de request-URI uit en
     * valideren we het pad via [FilePaths] (geen {@code ..}, geen
     * dubbele slashes).
     */
    private List<String> pathSegments(HttpServletRequest request) {
        String raw = request.getRequestURI();
        String prefix = "/files/";
        if (!raw.startsWith(prefix)) {
            return null;
        }
        String rest = raw.substring(prefix.length());
        try {
            rest = URLDecoder.decode(rest, StandardCharsets.UTF_8);
        } catch (IllegalArgumentException ignored) {
            // Ongeldige encoding → parsePath wijst het pad af → 404.
        }
        return FilePaths.parsePath(rest);
    }

    /**
     * Normaliseert de client-content-type ({@code image/jpeg; charset=…},
     * case-variaties) naar de kale type; {@code null} ontkenbaar.
     */
    private static String normalizeContentType(String raw) {
        if (raw == null) {
            return null;
        }
        String type = raw.split(";")[0].trim().toLowerCase(Locale.ROOT);
        return type.isEmpty() ? null : type;
    }
}
