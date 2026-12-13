package be.kitchensync.file.domain;

import org.junit.jupiter.api.Test;

import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Pad- en tenantlogica (API.md §7, §2.3) — pure unit-tests, géén
 * infrastructuur.
 */
class FilePathsTest {

    private static final String HOUSEHOLD = "11111111-2222-3333-4444-555555555555";
    private static final String OBJECT_ID = "abcdef01-2345-6789-abcd-ef0123456789";

    // ── uploadKey ───────────────────────────────────────────────────────

    @Test
    void uploadKey_avatars_isTenantGescopet() {
        assertThat(FilePaths.uploadKey(FileScope.avatars, HOUSEHOLD, null, OBJECT_ID, "jpg"))
                .isEqualTo(HOUSEHOLD + "/avatars/" + OBJECT_ID + ".jpg");
    }

    @Test
    void uploadKey_recipesZonderRecipeId() {
        assertThat(FilePaths.uploadKey(FileScope.recipes, HOUSEHOLD, null, OBJECT_ID, "png"))
                .isEqualTo(HOUSEHOLD + "/recipes/" + OBJECT_ID + ".png");
    }

    @Test
    void uploadKey_recipesMetRecipeId_isGalerijOnderRecept() {
        assertThat(FilePaths.uploadKey(FileScope.recipes, HOUSEHOLD, "recept-1", OBJECT_ID, "jpg"))
                .isEqualTo(HOUSEHOLD + "/recipes/recept-1/" + OBJECT_ID + ".jpg");
    }

    @Test
    void uploadKey_catalog_isPubliekZonderTenantSegment() {
        // Een householdId mag er meegegeven worden, maar telt niet mee
        // (catalog is globaal).
        assertThat(FilePaths.uploadKey(FileScope.catalog, HOUSEHOLD, null, OBJECT_ID, "png"))
                .isEqualTo("public/catalog/" + OBJECT_ID + ".png");
    }

    // ── parsePath ───────────────────────────────────────────────────────

    @Test
    void parsePath_validePad() {
        assertThat(FilePaths.parsePath(HOUSEHOLD + "/avatars/" + OBJECT_ID + ".jpg"))
                .hasSize(3);
    }

    @Test
    void parsePath_verwerptPadTraversal() {
        assertThat(FilePaths.parsePath("h1/../secreet.jpg")).isNull();
        assertThat(FilePaths.parsePath("h1/a/../../b.jpg")).isNull();
    }

    @Test
    void parsePath_verwerptLegeSegmentEnDubbeleSlash() {
        assertThat(FilePaths.parsePath("h1//avatars/x.jpg")).isNull();
        assertThat(FilePaths.parsePath("h1/avatars/")).isNull();
        assertThat(FilePaths.parsePath("")).isNull();
        assertThat(FilePaths.parsePath(null)).isNull();
    }

    // ── Tenant-check ────────────────────────────────────────────────────

    @Test
    void tenantMatches_exactMatch() {
        List<String> segments = FilePaths.parsePath(HOUSEHOLD + "/avatars/x.jpg");
        assertThat(FilePaths.tenantMatches(segments, HOUSEHOLD)).isTrue();
    }

    @Test
    void tenantMatches_mismatchIsFalse() {
        List<String> segments = FilePaths.parsePath(HOUSEHOLD + "/avatars/x.jpg");
        assertThat(FilePaths.tenantMatches(segments, "ander-huishouden")).isFalse();
    }

    @Test
    void tenantMatches_ondersteSegmentMoetHuisZijn() {
        // "public" is géén household-id → een pad "public/…" is publiek,
        // dus tenantMatches mag nooit true zijn voor een publiek pad.
        List<String> segments = FilePaths.parsePath("public/catalog/x.jpg");
        assertThat(FilePaths.tenantMatches(segments, "public")).isFalse();
    }

    @Test
    void isPublic_alleenPublicPrefix() {
        assertThat(FilePaths.isPublic(FilePaths.parsePath("public/catalog/x.jpg"))).isTrue();
        assertThat(FilePaths.isPublic(FilePaths.parsePath(HOUSEHOLD + "/avatars/x.jpg"))).isFalse();
    }
}
