package be.kitchensync.file.seed;

import be.kitchensync.file.store.MediaStore;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.core.io.ClassPathResource;
import org.springframework.stereotype.Component;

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
     * De gegenereerde afbeelding vanaf de classpath; bij afwezigheid de
     * deterministische tegel (zelfde uitval-patroon als de catalogus).
     */
    private static byte[] generated(String slug, String label) throws java.io.IOException {
        ClassPathResource resource = new ClassPathResource(RecipePhotos.resourceFor(slug));
        if (resource.exists()) {
            try (InputStream in = resource.getInputStream()) {
                byte[] bytes = in.readAllBytes();
                if (bytes.length > 0) {
                    return bytes;
                }
            }
            log.warn("Recept-afbeelding {} is leeg — val terug op een tegel",
                    RecipePhotos.resourceFor(slug));
        }
        return PngGenerator.tile(label, CatalogPhotos.colorFor(slug));
    }
}
