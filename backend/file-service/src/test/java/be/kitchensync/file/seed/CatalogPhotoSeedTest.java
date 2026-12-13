package be.kitchensync.file.seed;

import be.kitchensync.file.store.InMemoryMediaStore;
import be.kitchensync.file.store.MediaStore;
import org.junit.jupiter.api.Test;

import javax.imageio.ImageIO;
import java.io.ByteArrayInputStream;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * End-to-end test (zonder Spring-context) van de catalogus-foto-seed: na
 * {@code run} staan er exact 30 tegels op {@code public/catalog/{slug}.png},
 * met de juiste content-type en écht-leesbare PNG-inhoud. Ook idempotentie:
 * een tweede {@code run} verandert de key-set niet.
 */
class CatalogPhotoSeedTest {

    private final InMemoryMediaStore store = new InMemoryMediaStore();
    private final CatalogPhotoSeed seed = new CatalogPhotoSeed(store);

    @Test
    void seedsExactlyTheCatalogPhotos() throws Exception {
        seed.run(null);

        assertThat(store.keys()).hasSize(30);
        for (CatalogPhotos.Photo photo : CatalogPhotos.PHOTOS) {
            String key = "public/catalog/" + photo.slug() + ".png";
            MediaStore.StoredObject obj = store.get(key).orElseThrow();
            assertThat(obj.contentType()).isEqualTo("image/png");
            assertThat(ImageIO.read(new ByteArrayInputStream(obj.bytes()))).isNotNull();
        }
    }

    @Test
    void runIsIdempotent() {
        seed.run(null);
        int afterFirst = store.keys().size();
        seed.run(null);
        assertThat(store.keys()).hasSize(afterFirst);
    }

    @Test
    void failureDoesNotAbortRemainingPhotos() {
        // Store die faalt op één specifieke key, maar de rest laat slagen.
        MediaStore flaky = new MediaStore() {
            private final InMemoryMediaStore backing = new InMemoryMediaStore();

            @Override
            public void put(String key, byte[] bytes, String contentType) {
                if (key.endsWith("/melk.png")) {
                    throw new MediaStore.StorageException("simulated outage", null);
                }
                backing.put(key, bytes, contentType);
            }

            @Override
            public java.util.Optional<MediaStore.StoredObject> get(String key) {
                return backing.get(key);
            }

            @Override
            public boolean delete(String key) {
                return backing.delete(key);
            }
        };
        new CatalogPhotoSeed(flaky).run(null);

        // 29 van de 30 zijn er; de gefaalde ontbreekt, de rest slaagt.
        assertThat(flaky.get("public/catalog/melk.png")).isEmpty();
        assertThat(flaky.get("public/catalog/boter.png")).isPresent();
    }
}
