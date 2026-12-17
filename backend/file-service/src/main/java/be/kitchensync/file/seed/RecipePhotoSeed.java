package be.kitchensync.file.seed;

import be.kitchensync.file.store.MediaStore;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.core.io.ClassPathResource;
import org.springframework.stereotype.Component;

import java.io.IOException;
import java.io.InputStream;

/**
 * Seedt bij opstart de afbeeldingen voor de globale receptencatalogus
 * (API.md §4/§7): per recept-slug één afbeelding op
 * {@code public/recipes/{slug}.png} — exact de key die recipe-service
 * als {@code photoRef} ({@code files/public/recipes/{slug}.png}) opslaat
 * (zelfde conventie als {@link CatalogPhotoSeed} voor de producttegels).
 *
 * <p><b>Bytes:</b> bij voorkeur de in de repo opgenomen, gegenereerde
 * afbeelding ({@code seed/recipes/{slug}.png} op de classpath — lokale
 * Qwen-Image-gen); ontbreekt die, dan een deterministische tegel via
 * {@link PngGenerator} (zelfde uitval-afbeelding als de catalogus).
 *
 * <p><b>Idempotent:</b> {@code put} overschrijft, dus herstarten of een
 * tweede opstart is veilig (zelfde afbeeldingen, zelfde keys).
 *
 * <p><b>Robuust:</b> een onbereikbare S3 mag de app niet crashen (zelfde
 * houding als {@link CatalogPhotoSeed}) — een mislukte put wordt gelogd
 * en de seed gaat door, met een samenvatting aan het eind.
 *
 * <p><b>Gated:</b> staat standaard <i>uit</i> in test-contexts (die een
 * exacte key-telling verwachten) en in opzetten zonder bucket; aanzetten
 * via {@code kitchensync.recipe.photos.seed=true} (dev-default: aan,
 * zie {@code application.yml} — AGENTS.md "env-vars met dev-defaults").
 */
@Component
@ConditionalOnProperty(name = "kitchensync.recipe.photos.seed",
        havingValue = "true", matchIfMissing = false)
public class RecipePhotoSeed implements ApplicationRunner {

    private static final Logger log = LoggerFactory.getLogger(RecipePhotoSeed.class);
    private static final String CONTENT_TYPE = "image/png";

    /** Aantal pogingen bij een transient classpath-lezen (bijv. AV-scan). */
    private static final int MAX_ATTEMPTS = 10;
    /** Basis-wachtlijn (ms) voor de lineaire backoff tussen pogingen. */
    private static final long BACKOFF_MS = 400L;
    /** Max-wachtlijn (ms) per pauze, om de totale retry-duur begrensd te houden. */
    private static final long BACKOFF_CAP_MS = 1500L;

    private final MediaStore store;

    public RecipePhotoSeed(MediaStore store) {
        this.store = store;
    }

    @Override
    public void run(ApplicationArguments args) {
        int ok = 0;
        int failed = 0;
        for (RecipePhotos.Photo photo : RecipePhotos.PHOTOS) {
            String key = "public/recipes/" + photo.slug() + ".png";
            try {
                byte[] png = generated(photo.slug(), photo.label());
                store.put(key, png, CONTENT_TYPE);
                ok++;
            } catch (Exception e) {
                failed++;
                log.error("Recept-afbeelding {} kon niet worden opgeslagen: {}",
                        key, e.getMessage());
            }
        }
        if (failed > 0) {
            log.error("Recept-foto's: {}/{} gelukt, {} mislukt (opslag onbereikbaar?)",
                    ok, ok + failed, failed);
        } else {
            log.info("Recept-foto's: {} afbeelding(en) ge-seed op public/recipes/", ok);
        }
    }

    /**
     * De gegenereerde afbeelding vanaf de classpath; bij afwezigheid of een
     * niet-hersteld transient-lezen de deterministische tegel (zelfde
     * uitval-patroon als de catalogus).
     */
    private static byte[] generated(String slug, String label) {
        String resourcePath = RecipePhotos.resourceFor(slug);
        if (new ClassPathResource(resourcePath).exists()) {
            try {
                byte[] bytes = readClasspathResource(resourcePath);
                if (bytes.length > 0) {
                    return bytes;
                }
                log.warn("Recept-afbeelding {} is leeg — val terug op een tegel", resourcePath);
            } catch (IOException e) {
                log.warn("Recept-afbeelding {} niet leesbaar na {} pogingen — val terug op een tegel: {}",
                        resourcePath, MAX_ATTEMPTS, e.getMessage());
            }
        }
        return PngGenerator.tile(label, CatalogPhotos.colorFor(slug));
    }

    /**
     * Lees een classpath-bron met beperkte retry: een transient
     * {@code FileNotFoundException} (bijv. Windows Defender/AV die een bestand
     * kort niet opent tijdens het scannen van een reeks grote PNG's) mag de
     * read niet laten mislukken — poos en probeer opnieuw. Package-private
     * zodat de seed-tests exact dezelfde (herstelde) bytes kunnen lezen.
     */
    /**
     * Tolerante variant: {@code null} als het na alle pogingen nog steeds
     * niet leesbaar is (bv. een transient AV-scan die het bestand niet opent).
     * Package-private voor de seed-tests.
     */
    static byte[] tryReadClasspathResource(String path) {
        try {
            return readClasspathResource(path);
        } catch (IOException e) {
            return null;
        }
    }

    static byte[] readClasspathResource(String path) throws IOException {
        IOException last = null;
        for (int attempt = 1; attempt <= MAX_ATTEMPTS; attempt++) {
            try (InputStream in = new ClassPathResource(path).getInputStream()) {
                return in.readAllBytes();
            } catch (IOException e) {
                last = e;
            }
            if (attempt < MAX_ATTEMPTS) {
                try {
                    Thread.sleep(Math.min(BACKOFF_MS * attempt, BACKOFF_CAP_MS));
                } catch (InterruptedException ie) {
                    Thread.currentThread().interrupt();
                    break;
                }
            }
        }
        throw last;
    }
}
