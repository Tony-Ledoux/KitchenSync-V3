package be.kitchensync.file.seed;

import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Unit-tests op de catalogus-foto-lijst (API.md §4): 32 unieke slugs,
 * geen lege labels, deterministische kleuren.
 *
 * <p>De sync met recipe-service ({@code ProductCatalog}) wordt hier alleen
 * deels geborgd (grootte/unieke slugs); de daadwerkelijke 1-op-1-overeenkomst
 * van slugs is een cross-service-conventie (zie CatalogPhotos javadoc).
 */
class CatalogPhotosTest {

    @Test
    void thirtyTwoPhotos() {
        assertThat(CatalogPhotos.PHOTOS).hasSize(32);
    }

    @Test
    void slugsAreUniqueAndNonBlank() {
        assertThat(CatalogPhotos.PHOTOS.stream().map(CatalogPhotos.Photo::slug))
                .doesNotHaveDuplicates()
                .allSatisfy(slug -> assertThat(slug).isNotBlank());
    }

    @Test
    void labelsAreNonBlank() {
        CatalogPhotos.PHOTOS.forEach(p -> assertThat(p.label()).isNotBlank());
    }

    @Test
    void colorForIsDeterministicAndInRange() {
        assertThat(CatalogPhotos.colorFor("melk")).isEqualTo(CatalogPhotos.colorFor("melk"));
        assertThat(CatalogPhotos.colorFor("melk"))
                .isBetween(0x000000, 0xFFFFFF)
                .isNotEqualTo(CatalogPhotos.colorFor("chocolade"));
    }
}
