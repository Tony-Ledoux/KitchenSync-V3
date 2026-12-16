package be.kitchensync.recipe.service;

import be.kitchensync.recipe.domain.LocationType;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;

import java.util.List;
import java.util.Set;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Unit-tests op de canonieke seed-data (API.md §4): 32 producten,
 * 10 categorieën, allergenen = geldige EU-14-slugs, storage-keys =
 * geldige LocationType's, deterministische ids.
 */
class ProductCatalogTest {

    private static final Set<String> EU14 = AllergenCatalog.EU14.stream()
            .map(AllergenCatalog.Entry::id)
            .collect(java.util.stream.Collectors.toSet());

    @Test
    void productsTotal32() {
        assertThat(ProductCatalog.PRODUCTS).hasSize(32);
    }

    @Test
    void categoriesTotal10() {
        assertThat(ProductCatalog.CATEGORIES).hasSize(10);
    }

    @Test
    void everyProductReferencesASeededCategory() {
        Set<String> categorySlugs = ProductCatalog.CATEGORIES.stream()
                .map(ProductCatalog.CategoryEntry::slug)
                .collect(java.util.stream.Collectors.toSet());
        for (ProductCatalog.ProductEntry p : ProductCatalog.PRODUCTS) {
            assertThat(categorySlugs)
                    .as("categorie van '%s'", p.name())
                    .contains(p.categorySlug());
        }
    }

    @Nested
    class Allergens {
        @Test
        void allAllergensAreValidEu14Slugs() {
            for (ProductCatalog.ProductEntry p : ProductCatalog.PRODUCTS) {
                for (String allergen : p.allergens()) {
                    assertThat(EU14)
                            .as("allergene '%s' van '%s'", allergen, p.name())
                            .contains(allergen);
                }
            }
        }

        @Test
        void knownProductsCarryExpectedAllergens() {
            assertThat(slug("melk").allergens()).containsExactly("melk");
            assertThat(slug("kaas").allergens()).containsExactly("melk");
            assertThat(slug("ham").allergens()).containsExactly("soja");
            assertThat(slug("worst").allergens()).contains("gluten", "melk");
            assertThat(slug("brood").allergens()).contains("gluten", "sesam");
            assertThat(slug("pasta").allergens()).contains("gluten", "eieren");
            assertThat(slug("chocolade").allergens()).contains("melk", "noten");
            assertThat(slug("tonijn-blik").allergens()).contains("vis", "sulfiet");
        }

        @Test
        void pantrySeasoningsCarryNoAllergens() {
            // Peper en zout zijn geen EU-14-allergeen.
            assertThat(slug("peper").allergens()).isEmpty();
            assertThat(slug("zout").allergens()).isEmpty();
        }
    }

    @Nested
    class Storage {
        @Test
        void preferredLocationIsARealStorageType() {
            for (ProductCatalog.ProductEntry p : ProductCatalog.PRODUCTS) {
                assertThat(p.preferred()).isIn(LocationType.KAST, LocationType.IJSKAST, LocationType.DIEPVRIEZER);
            }
        }

        @Test
        void closedKeysAreRealStorageTypes() {
            for (ProductCatalog.ProductEntry p : ProductCatalog.PRODUCTS) {
                for (LocationType key : p.closed().keySet()) {
                    assertThat(key).isIn(LocationType.KAST, LocationType.IJSKAST, LocationType.DIEPVRIEZER);
                }
            }
        }

        @Test
        void pantrySeasoningsStoreClosedInCabinet() {
            // Peper/zout zijn droge basisproducten: voorkeur kast, gesloten
            // 3 jaar houdbaar (zelfde conventie als suiker/olijfolie).
            assertThat(slug("peper").preferred()).isEqualTo(LocationType.KAST);
            assertThat(slug("peper").closed()).containsEntry(LocationType.KAST, "P36M");
            assertThat(slug("peper").open()).isEmpty();
            assertThat(slug("zout").preferred()).isEqualTo(LocationType.KAST);
            assertThat(slug("zout").closed()).containsEntry(LocationType.KAST, "P36M");
            assertThat(slug("zout").open()).isEmpty();
        }

        @Test
        void everyProductHasAtLeastOneClosedRule() {
            for (ProductCatalog.ProductEntry p : ProductCatalog.PRODUCTS) {
                assertThat(p.closed())
                        .as("closed-regels van '%s'", p.name())
                        .isNotEmpty();
            }
        }

        /**
         * ISO-8601-duur: optioneel datadeel (Y/M/D) + optioneel tijdsdeel
         * (T H/M/S) — dekt bv. {@code P3M}, {@code P14D}, {@code PT24H}
         * (uren voor vlees in de koelkast) én combinaties ({@code P14DT12H}).
         */
        private static final java.util.regex.Pattern ISO_DURATION =
                java.util.regex.Pattern.compile(
                        "^P(?:(?:\\d+Y)?(?:\\d+M)?(?:\\d+D)?)?(?:T(?:\\d+H)?(?:\\d+M)?(?:\\d+S)?)?$");

        @Test
        void closedRuleValuesAreExpOrIsoDuration() {
            for (ProductCatalog.ProductEntry p : ProductCatalog.PRODUCTS) {
                for (String value : p.closed().values()) {
                    assertThat(value)
                            .as("closed-waarde '%s' van '%s'", value, p.name())
                            .satisfiesAnyOf(
                                    v -> assertThat(v).isEqualTo("EXP"),
                                    v -> assertThat(v).matches(ISO_DURATION)
                            );
                }
            }
        }
    }

    @Nested
    class DeterministicIds {
        @Test
        void productIdsAreStableUuids() {
            for (ProductCatalog.ProductEntry p : ProductCatalog.PRODUCTS) {
                UUID id = ProductCatalog.idFor(p.slug());
                UUID again = ProductCatalog.idFor(p.slug());
                assertThat(id).isEqualTo(again);
                assertThat(id.version()).isEqualTo(3);
            }
        }

        @Test
        void productIdsAreUnique() {
            List<UUID> ids = ProductCatalog.PRODUCTS.stream()
                    .map(p -> ProductCatalog.idFor(p.slug()))
                    .toList();
            assertThat(ids).doesNotHaveDuplicates();
        }

        @Test
        void categoryIdsAreStableAndUnique() {
            List<UUID> ids = ProductCatalog.CATEGORIES.stream()
                    .map(c -> ProductCatalog.categoryIdFor(c.slug()))
                    .toList();
            assertThat(ids).doesNotHaveDuplicates();
            for (ProductCatalog.CategoryEntry c : ProductCatalog.CATEGORIES) {
                assertThat(ProductCatalog.categoryIdFor(c.slug()).version()).isEqualTo(3);
            }
        }
    }

    private static ProductCatalog.ProductEntry slug(String slug) {
        return ProductCatalog.PRODUCTS.stream()
                .filter(p -> p.slug().equals(slug))
                .findFirst()
                .orElseThrow(() -> new AssertionError("product niet gevonden: " + slug));
    }
}
