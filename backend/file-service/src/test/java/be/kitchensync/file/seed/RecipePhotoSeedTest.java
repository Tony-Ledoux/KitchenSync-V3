package be.kitchensync.file.seed;

import be.kitchensync.file.store.InMemoryMediaStore;
import be.kitchensync.file.store.MediaStore;
import org.junit.jupiter.api.Test;
import org.springframework.core.io.ClassPathResource;

import javax.imageio.ImageIO;
import java.io.ByteArrayInputStream;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * End-to-end test (zonder Spring-context) van de recept-foto-seed: na
 * {@code run} staan er exact 4 afbeeldingen op
 * {@code public/recipes/{slug}.png}, met de juiste content-type en
 * écht-leesbare PNG-inhoud. De bytes komen uit de in de repo opgenomen
 * gegenereerde afbeeldingen (classpath), niet uit de tegelfallback.
 * Ook idempotentie en fault-tolerance (zelfde contract als
 * [CatalogPhotoSeedTest]).
 */
class RecipePhotoSeedTest {

    private final InMemoryMediaStore store = new InMemoryMediaStore();
    private final RecipePhotoSeed seed = new RecipePhotoSeed(store);

    @Test
    void seedsExactlyTheRecipePhotos() throws Exception {
        seed.run(null);

        assertThat(store.keys()).hasSize(4);
        for (RecipePhotos.Photo photo : RecipePhotos.PHOTOS) {
            String key = "public/recipes/" + photo.slug() + ".png";
            MediaStore.StoredObject obj = store.get(key).orElseThrow();
            assertThat(obj.contentType()).isEqualTo("image/png");
            assertThat(ImageIO.read(new ByteArrayInputStream(obj.bytes()))).isNotNull();
        }
    }

    @Test
    void usesGeneratedImagesFromClasspath() throws Exception {
        // De gegenereerde afbeeldingen zitten in de (main-)resources op de
        // test-classpath: de ge-seede bytes moeten byte-voor-byte met de
        // classpath-bron overeenkomen — géén tegelfallback.
        seed.run(null);
        for (RecipePhotos.Photo photo : RecipePhotos.PHOTOS) {
            byte[] expected = new ClassPathResource(
                    RecipePhotos.resourceFor(photo.slug())).getInputStream().readAllBytes();
            MediaStore.StoredObject obj = store.get(
                    "public/recipes/" + photo.slug() + ".png").orElseThrow();
            assertThat(obj.bytes()).isEqualTo(expected);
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
                if (key.endsWith("/kipstoofpot.png")) {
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
        new RecipePhotoSeed(flaky).run(null);

        // 3 van de 4 zijn er; de gefaalde ontbreekt, de rest slaagt.
        assertThat(flaky.get("public/recipes/kipstoofpot.png")).isEmpty();
        assertThat(flaky.get("public/recipes/pasta-tomaten-kaas.png")).isPresent();
    }
}
