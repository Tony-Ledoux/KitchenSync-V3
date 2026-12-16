package be.kitchensync.file.seed;

import be.kitchensync.file.store.MediaStore;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.stereotype.Component;

/**
 * Seedt bij opstart de 32 test-afbeeldingen voor de globale
 * productcatalogus (API.md §4/§7): per product-slug één gegenereerde
 * PNG-tegel op {@code public/catalog/{slug}.png} — exact de key die
 * recipe-service als {@code photoRef} ({@code files/public/catalog/{slug}.png})
 * opslaat.
 *
 * <p><b>Idempotent:</b> {@code put} overschrijdt, dus herstarten of een
 * tweede opstart is veilig (dezelfde 32 tegels, zelfde keys).
 *
 * <p><b>Robuust:</b> een onbereikbare S3 mag de app niet crashen (zelfde
 * houding als {@code S3Config.ensureBucket}) — een mislukte put wordt
 * gelogd en de seed gaat door, met een samenvatting aan het eind.
 *
 * <p><b>Gated:</b> staat standaard <i>uit</i> in test-contexts (die een
 * exacte key-telling verwachten) en in opzetten zonder bucket; aanzetten
 * via {@code kitchensync.catalog.photos.seed=true} (dev-default: aan,
 * zie {@code application.yml} — AGENTS.md "env-vars met dev-defaults").
 */
@Component
@ConditionalOnProperty(name = "kitchensync.catalog.photos.seed",
        havingValue = "true", matchIfMissing = false)
public class CatalogPhotoSeed implements ApplicationRunner {

    private static final Logger log = LoggerFactory.getLogger(CatalogPhotoSeed.class);
    private static final String CONTENT_TYPE = "image/png";

    private final MediaStore store;

    public CatalogPhotoSeed(MediaStore store) {
        this.store = store;
    }

    @Override
    public void run(ApplicationArguments args) {
        int ok = 0;
        int failed = 0;
        for (CatalogPhotos.Photo photo : CatalogPhotos.PHOTOS) {
            String key = "public/catalog/" + photo.slug() + ".png";
            try {
                byte[] png = PngGenerator.tile(photo.label(), CatalogPhotos.colorFor(photo.slug()));
                store.put(key, png, CONTENT_TYPE);
                ok++;
            } catch (Exception e) {
                failed++;
                log.error("Catalogus-tegel {} kon niet worden opgeslagen: {}",
                        key, e.getMessage());
            }
        }
        if (failed > 0) {
            log.error("Catalogus-foto's: {}/{} gelukt, {} mislukt (opslag onbereikbaar?)",
                    ok, ok + failed, failed);
        } else {
            log.info("Catalogus-foto's: {} PNG-tegel(s) ge-seed op public/catalog/", ok);
        }
    }
}
