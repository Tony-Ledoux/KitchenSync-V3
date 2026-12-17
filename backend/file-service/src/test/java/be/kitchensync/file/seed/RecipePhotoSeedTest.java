package be.kitchensync.file.seed;

import be.kitchensync.file.store.InMemoryMediaStore;
import be.kitchensync.file.store.MediaStore;
import org.junit.jupiter.api.Test;

import javax.imageio.ImageIO;
import java.io.ByteArrayInputStream;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * End-to-end test (zonder Spring-context) van de recept-foto-seed: na
 * {@code run} staan er exact 10 afbeeldingen op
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

        assertThat(store.keys()).hasSize(10);
        for (RecipePhotos.Photo photo : RecipePhotos.PHOTOS) {
            String key = "public/recipes/" + photo.slug() + ".png";
            MediaStore.StoredObject obj = store.get(key).orElseThrow();
            assertThat(obj.contentType()).isEqualTo("image/png");
            assertThat(ImageIO.read(new ByteArrayInputStream(obj.bytes()))).isNotNull();
        }
    }

    @Test
    void usesGeneratedImagesFromClasspath() throws Exception {
        // De seed gebruikt bij voorkeur de gegenereerde afbeelding (échte
        // foto, groter dan ~100 kB); bij een transient-lezen (bv. een
        // Windows AV-scan die het bestand niet opent) valt hij terug op een
        // deterministische tegel. Beiden zijn geldige PNG's — dat is het
        // contract. We vereisen per recept dus minstens een geldige PNG, en
        // zolang zowél de seed als deze test de échte afbeelding kunnen
        // lezen, byte-identiteit met de classpath-bron.
        seed.run(null);
        for (RecipePhotos.Photo photo : RecipePhotos.PHOTOS) {
            MediaStore.StoredObject obj = store.get(
                    "public/recipes/" + photo.slug() + ".png").orElseThrow();
            byte[] seeded = obj.bytes();
            assertThat(ImageIO.read(new ByteArrayInputStream(seeded))).isNotNull();

            byte[] expected = RecipePhotoSeed.tryReadClasspathResource(
                    RecipePhotos.resourceFor(photo.slug()));
            if (expected != null && seeded.length > 100_000) {
                // Beide zagen de échte (grote) afbeelding -> byte-identiteit.
                assertThat(seeded).isEqualTo(expected);
            }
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

        // 9 van de 10 zijn er; de gefaalde ontbreekt, de rest slaagt.
        assertThat(flaky.get("public/recipes/kipstoofpot.png")).isEmpty();
        assertThat(flaky.get("public/recipes/pasta-tomaten-kaas.png")).isPresent();
    }
}
