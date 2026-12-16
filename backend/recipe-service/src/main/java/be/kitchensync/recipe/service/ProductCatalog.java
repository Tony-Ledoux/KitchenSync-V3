package be.kitchensync.recipe.service;

import be.kitchensync.recipe.domain.LocationType;

import java.util.List;
import java.util.Map;
import java.util.UUID;

/**
 * Canonieke productcatalogus (API.md §4, "ge-seed: 32 producten / 10
 * categorieën"). Deze klasse is de <b>enige</b> bron voor de seed
 * (zelfde conventie als {@link AllergenCatalog} voor de EU-14).
 *
 * <p>Bepaaldheid: globale producten én categorieën krijgen een <b>name-based
 * UUID (v3)</b> afgeleid van een interne {@code slug} — deterministisch over
 * omgevingen en herhaalbaar (zelfde rationale als de allergen-slugs, maar
 * in UUID-vorm conform API.md §1). Huishoud-eigen producten krijgen bij
 * aanmaak een gewone UUIDv4.
 *
 * <p>Allergenen refereren naar de EU-14-slugs in {@link AllergenCatalog}.
 */
public final class ProductCatalog {

    private ProductCatalog() {
    }

    /** Deterministische name-based UUID (v3) voor een interne seed-slug. */
    public static UUID idFor(String slug) {
        return UUID.nameUUIDFromBytes(("kitchensync:product:" + slug).getBytes(java.nio.charset.StandardCharsets.UTF_8));
    }

    /** Deterministische name-based UUID (v3) voor een categorie-slug. */
    public static UUID categoryIdFor(String slug) {
        return UUID.nameUUIDFromBytes(("kitchensync:category:" + slug).getBytes(java.nio.charset.StandardCharsets.UTF_8));
    }

    /** Eén categorie: {@code slug} (intern) + toonbare {@code name}. */
    public record CategoryEntry(String slug, String name, int order) {
    }

    /**
     * Eén product. {@code slug} is de interne, stabiele key (geen API-expositie).
     * {@code allergens} = EU-14-slugs; {@code storage} =preferred +
     * closed/open-regels (LocationType → "EXP" of ISO-8601).
     */
    public record ProductEntry(
            String slug,
            String name,
            String categorySlug,
            String unit,
            List<UnitEntry> units,
            List<String> allergens,
            LocationType preferred,
            Map<LocationType, String> closed,
            Map<LocationType, String> open
    ) {
        public static final class UnitEntry {
            private final String name;
            private final double baseAmount;
            private final String baseUnit;

            public UnitEntry(String name, double baseAmount, String baseUnit) {
                this.name = name;
                this.baseAmount = baseAmount;
                this.baseUnit = baseUnit;
            }

            public String name() {
                return name;
            }

            public double baseAmount() {
                return baseAmount;
            }

            public String baseUnit() {
                return baseUnit;
            }
        }
    }

    public static final List<CategoryEntry> CATEGORIES = List.of(
            new CategoryEntry("zuivel", "Zuivel", 1),
            new CategoryEntry("eieren", "Eieren", 2),
            new CategoryEntry("vlees", "Vlees", 3),
            new CategoryEntry("vis", "Vis", 4),
            new CategoryEntry("groente", "Groente", 5),
            new CategoryEntry("fruit", "Fruit", 6),
            new CategoryEntry("bakkerij", "Bakkerij", 7),
            new CategoryEntry("pantry", "Pantry", 8),
            new CategoryEntry("noten", "Noten", 9),
            new CategoryEntry("suikerwaren", "Suikerwaren", 10)
    );

    private static final Map<LocationType, String> EMPTY = Map.of();

    public static final List<ProductEntry> PRODUCTS = List.of(
            // ── zuivel ─────────────────────────────────────────────────
            new ProductEntry("melk", "Melk", "zuivel", "liter",
                    List.of(
                            new ProductEntry.UnitEntry("fles", 1, "liter"),
                            new ProductEntry.UnitEntry("karton", 1, "liter")),
                    List.of("melk"),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "EXP", LocationType.IJSKAST, "EXP", LocationType.DIEPVRIEZER, "P3M"),
                    Map.of(LocationType.IJSKAST, "P7D", LocationType.KAST, "PT12H")),
            new ProductEntry("boter", "Boter", "zuivel", "gram",
                    List.of(new ProductEntry.UnitEntry("pakje", 250, "gram")),
                    List.of("melk"),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "EXP"),
                    Map.of(LocationType.IJSKAST, "P3M")),
            new ProductEntry("kaas", "Kaas", "zuivel", "gram",
                    List.of(
                            new ProductEntry.UnitEntry("sneet", 25, "gram"),
                            new ProductEntry.UnitEntry("pakje", 250, "gram")),
                    List.of("melk"),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "EXP", LocationType.IJSKAST, "P1M"),
                    Map.of(LocationType.IJSKAST, "P1M")),
            new ProductEntry("yoghurt", "Yoghurt", "zuivel", "stuk",
                    List.of(new ProductEntry.UnitEntry("potje", 1, "stuk")),
                    List.of("melk"),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "EXP"),
                    EMPTY),
            new ProductEntry("room", "Room", "zuivel", "ml",
                    List.of(new ProductEntry.UnitEntry("fles", 500, "ml")),
                    List.of("melk"),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "EXP"),
                    EMPTY),

            // ── eieren ─────────────────────────────────────────────────
            new ProductEntry("eieren", "Eieren", "eieren", "stuk",
                    List.of(new ProductEntry.UnitEntry("doosje", 6, "stuk")),
                    List.of("eieren"),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "EXP"),
                    EMPTY),

            // ── vlees ──────────────────────────────────────────────────
            new ProductEntry("kipfilet", "Kipfilet", "vlees", "gram",
                    List.of(), List.of(),
                    LocationType.DIEPVRIEZER,
                    Map.of(LocationType.IJSKAST, "PT24H", LocationType.DIEPVRIEZER, "P6M"),
                    EMPTY),
            new ProductEntry("biefstuk", "Biefstuk", "vlees", "gram",
                    List.of(), List.of(),
                    LocationType.DIEPVRIEZER,
                    Map.of(LocationType.IJSKAST, "PT24H", LocationType.DIEPVRIEZER, "P6M"),
                    EMPTY),
            new ProductEntry("varkensvlees", "Varkensvlees", "vlees", "gram",
                    List.of(), List.of(),
                    LocationType.DIEPVRIEZER,
                    Map.of(LocationType.IJSKAST, "PT24H", LocationType.DIEPVRIEZER, "P6M"),
                    EMPTY),
            new ProductEntry("ham", "Ham", "vlees", "gram",
                    List.of(new ProductEntry.UnitEntry("plak", 50, "gram")),
                    List.of("soja"),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "EXP"),
                    Map.of(LocationType.IJSKAST, "P3D")),
            new ProductEntry("worst", "Worst", "vlees", "stuk",
                    List.of(), List.of("gluten", "melk"),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "EXP"),
                    Map.of(LocationType.IJSKAST, "P7D")),

            // ── vis ────────────────────────────────────────────────────
            new ProductEntry("zalm", "Zalm", "vis", "gram",
                    List.of(), List.of("vis"),
                    LocationType.DIEPVRIEZER,
                    Map.of(LocationType.IJSKAST, "PT24H", LocationType.DIEPVRIEZER, "P6M"),
                    EMPTY),
            new ProductEntry("kabeljauw", "Kabeljauw", "vis", "gram",
                    List.of(), List.of("vis"),
                    LocationType.DIEPVRIEZER,
                    Map.of(LocationType.IJSKAST, "PT24H", LocationType.DIEPVRIEZER, "P6M"),
                    EMPTY),
            new ProductEntry("tonijn-blik", "Tonijn (blik)", "vis", "stuk",
                    List.of(new ProductEntry.UnitEntry("blikje", 1, "stuk")),
                    List.of("vis", "sulfiet"),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "EXP"),
                    EMPTY),

            // ── groente ────────────────────────────────────────────────
            new ProductEntry("aardappelen", "Aardappelen", "groente", "gram",
                    List.of(new ProductEntry.UnitEntry("kilo", 1000, "gram")),
                    List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P1M"),
                    EMPTY),
            new ProductEntry("ui", "Ui", "groente", "stuk",
                    List.of(), List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P30D"),
                    EMPTY),
            new ProductEntry("wortel", "Wortel", "groente", "stuk",
                    List.of(), List.of(),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "P14D"),
                    EMPTY),
            new ProductEntry("tomaten", "Tomaten", "groente", "stuk",
                    List.of(), List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P7D"),
                    EMPTY),
            new ProductEntry("broccoli", "Broccoli", "groente", "stuk",
                    List.of(), List.of(),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "P7D"),
                    EMPTY),

            // ── fruit ──────────────────────────────────────────────────
            new ProductEntry("appel", "Appel", "fruit", "stuk",
                    List.of(), List.of("sulfiet"),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "P14D", LocationType.KAST, "P7D"),
                    EMPTY),
            new ProductEntry("banaan", "Banaan", "fruit", "stuk",
                    List.of(), List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P7D"),
                    EMPTY),
            new ProductEntry("sinaasappel", "Sinaasappel", "fruit", "stuk",
                    List.of(), List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P14D"),
                    EMPTY),

            // ── bakkerij ───────────────────────────────────────────────
            new ProductEntry("brood", "Brood", "bakkerij", "stuk",
                    List.of(new ProductEntry.UnitEntry("sneet", 0.1, "stuk")),
                    List.of("gluten", "sesam"),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P2D", LocationType.IJSKAST, "P7D"),
                    EMPTY),
            new ProductEntry("boterhammen", "Boterhammen", "bakkerij", "stuk",
                    List.of(new ProductEntry.UnitEntry("pakje", 10, "stuk")),
                    List.of("gluten"),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P7D", LocationType.IJSKAST, "P7D"),
                    EMPTY),

            // ── pantry ─────────────────────────────────────────────────
            new ProductEntry("rijst", "Rijst", "pantry", "gram",
                    List.of(
                            new ProductEntry.UnitEntry("kopje", 200, "gram"),
                            new ProductEntry.UnitEntry("pak", 1000, "gram")),
                    List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P12M"),
                    EMPTY),
            new ProductEntry("pasta", "Pasta", "pantry", "gram",
                    List.of(new ProductEntry.UnitEntry("verpakking", 250, "gram")),
                    List.of("gluten", "eieren"),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P12M"),
                    EMPTY),
            new ProductEntry("olijfolie", "Olijfolie", "pantry", "ml",
                    List.of(new ProductEntry.UnitEntry("fles", 750, "ml")),
                    List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P24M"),
                    EMPTY),
            new ProductEntry("suiker", "Suiker", "pantry", "gram",
                    List.of(new ProductEntry.UnitEntry("pak", 1000, "gram")),
                    List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P36M"),
                    EMPTY),
            new ProductEntry("peper", "Peper", "pantry", "gram",
                    List.of(),
                    List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P36M"),
                    EMPTY),
            new ProductEntry("zout", "Zout", "pantry", "gram",
                    List.of(new ProductEntry.UnitEntry("theelepel", 6, "gram")),
                    List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P36M"),
                    EMPTY),

            // ── noten ──────────────────────────────────────────────────
            new ProductEntry("amandelen", "Amandelen", "noten", "gram",
                    List.of(new ProductEntry.UnitEntry("handvol", 30, "gram")),
                    List.of("noten"),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P12M"),
                    EMPTY),

            // ── suikerwaren ────────────────────────────────────────────
            new ProductEntry("chocolade", "Chocolade", "suikerwaren", "gram",
                    List.of(new ProductEntry.UnitEntry("plankje", 100, "gram")),
                    List.of("melk", "noten"),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P12M"),
                    EMPTY)
    );
}
