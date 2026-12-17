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

    /**
     * Productcategorieën (v0.1.31) — de 8 schappen zoals de gebruiker die
     * hanteert: verse groenten/fruit, vers vlees/vis, zuivel + charcuterie,
     * brood/granen/droogwaren, conserven/sauzen/kruiden, diepvries,
     * snacks/zoet en dranken. (vóór v0.1.31: 10 categorieën à la "Zuivel",
     * "Pantry", … — de dev-database wordt gewist, er is géén migratie.)
     */
    public static final List<CategoryEntry> CATEGORIES = List.of(
            new CategoryEntry("groenten-fruit", "Groenten & Fruit", 1),
            new CategoryEntry("vlees-vis-vervangers", "Vlees, Vis & Vervangers", 2),
            new CategoryEntry("zuivel-kaas-eieren", "Zuivel, Kaas & Eieren", 3),
            new CategoryEntry("brood-granen-droogwaren", "Brood, Granen & Droogwaren", 4),
            new CategoryEntry("conserven-sauzen-kruiden", "Conserven, Sauzen & Kruiden", 5),
            new CategoryEntry("diepvries", "Diepvries", 6),
            new CategoryEntry("snacks-zoet", "Snacks, Zoet", 7),
            new CategoryEntry("dranken", "Dranken", 8)
    );

    private static final Map<LocationType, String> EMPTY = Map.of();

    public static final List<ProductEntry> PRODUCTS = List.of(
            // ── zuivel, kaas & eieren ──
            new ProductEntry("melk", "Melk", "zuivel-kaas-eieren", "liter",
                    List.of(
                            new ProductEntry.UnitEntry("fles", 1, "liter"),
                            new ProductEntry.UnitEntry("karton", 1, "liter")),
                    List.of("melk"),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "EXP", LocationType.IJSKAST, "EXP", LocationType.DIEPVRIEZER, "P3M"),
                    Map.of(LocationType.IJSKAST, "P7D", LocationType.KAST, "PT12H")),
            new ProductEntry("boter", "Boter", "zuivel-kaas-eieren", "gram",
                    List.of(new ProductEntry.UnitEntry("pakje", 250, "gram")),
                    List.of("melk"),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "EXP"),
                    Map.of(LocationType.IJSKAST, "P3M")),
            new ProductEntry("kaas", "Kaas", "zuivel-kaas-eieren", "gram",
                    List.of(
                            new ProductEntry.UnitEntry("sneet", 25, "gram"),
                            new ProductEntry.UnitEntry("pakje", 250, "gram")),
                    List.of("melk"),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "EXP", LocationType.IJSKAST, "P1M"),
                    Map.of(LocationType.IJSKAST, "P1M")),
            new ProductEntry("yoghurt", "Yoghurt", "zuivel-kaas-eieren", "stuk",
                    List.of(new ProductEntry.UnitEntry("potje", 1, "stuk")),
                    List.of("melk"),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "EXP"),
                    EMPTY),
            new ProductEntry("room", "Room", "zuivel-kaas-eieren", "ml",
                    List.of(new ProductEntry.UnitEntry("fles", 500, "ml")),
                    List.of("melk"),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "EXP"),
                    EMPTY),
            new ProductEntry("eieren", "Eieren", "zuivel-kaas-eieren", "stuk",
                    List.of(new ProductEntry.UnitEntry("doosje", 6, "stuk")),
                    List.of("eieren"),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "EXP"),
                    EMPTY),

            // ── vlees, vis & vervangers ──
            new ProductEntry("kipfilet", "Kipfilet", "vlees-vis-vervangers", "gram",
                    List.of(), List.of(),
                    LocationType.DIEPVRIEZER,
                    Map.of(LocationType.IJSKAST, "PT24H", LocationType.DIEPVRIEZER, "P6M"),
                    EMPTY),
            new ProductEntry("biefstuk", "Biefstuk", "vlees-vis-vervangers", "gram",
                    List.of(), List.of(),
                    LocationType.DIEPVRIEZER,
                    Map.of(LocationType.IJSKAST, "PT24H", LocationType.DIEPVRIEZER, "P6M"),
                    EMPTY),
            new ProductEntry("varkensvlees", "Varkensvlees", "vlees-vis-vervangers", "gram",
                    List.of(), List.of(),
                    LocationType.DIEPVRIEZER,
                    Map.of(LocationType.IJSKAST, "PT24H", LocationType.DIEPVRIEZER, "P6M"),
                    EMPTY),
            // Charcuterie/vleeswaren hoort bij "Zuivel, Kaas & Eieren"
            // (gebruikerskeuze, v0.1.31) — het koelkast-schap.
            new ProductEntry("ham", "Ham", "zuivel-kaas-eieren", "gram",
                    List.of(new ProductEntry.UnitEntry("plak", 50, "gram")),
                    List.of("soja"),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "EXP"),
                    Map.of(LocationType.IJSKAST, "P3D")),
            new ProductEntry("worst", "Worst", "zuivel-kaas-eieren", "stuk",
                    List.of(), List.of("gluten", "melk"),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "EXP"),
                    Map.of(LocationType.IJSKAST, "P7D")),

            // ── vis + conserve ──
            new ProductEntry("zalm", "Zalm", "vlees-vis-vervangers", "gram",
                    List.of(), List.of("vis"),
                    LocationType.DIEPVRIEZER,
                    Map.of(LocationType.IJSKAST, "PT24H", LocationType.DIEPVRIEZER, "P6M"),
                    EMPTY),
            new ProductEntry("kabeljauw", "Kabeljauw", "vlees-vis-vervangers", "gram",
                    List.of(), List.of("vis"),
                    LocationType.DIEPVRIEZER,
                    Map.of(LocationType.IJSKAST, "PT24H", LocationType.DIEPVRIEZER, "P6M"),
                    EMPTY),
            // Blik = conserve (gebruikerskeuze, v0.1.31), niet vers vis.
            new ProductEntry("tonijn-blik", "Tonijn (blik)", "conserven-sauzen-kruiden", "stuk",
                    List.of(new ProductEntry.UnitEntry("blikje", 1, "stuk")),
                    List.of("vis", "sulfiet"),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "EXP"),
                    EMPTY),

            // ── groenten & fruit ──
            new ProductEntry("aardappelen", "Aardappelen", "groenten-fruit", "gram",
                    List.of(new ProductEntry.UnitEntry("kilo", 1000, "gram")),
                    List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P1M"),
                    EMPTY),
            new ProductEntry("ui", "Ui", "groenten-fruit", "stuk",
                    List.of(), List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P30D"),
                    EMPTY),
            new ProductEntry("wortel", "Wortel", "groenten-fruit", "stuk",
                    List.of(), List.of(),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "P14D"),
                    EMPTY),
            new ProductEntry("tomaten", "Tomaten", "groenten-fruit", "stuk",
                    List.of(), List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P7D"),
                    EMPTY),
            new ProductEntry("broccoli", "Broccoli", "groenten-fruit", "stuk",
                    List.of(), List.of(),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "P7D"),
                    EMPTY),
            new ProductEntry("appel", "Appel", "groenten-fruit", "stuk",
                    List.of(), List.of("sulfiet"),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "P14D", LocationType.KAST, "P7D"),
                    EMPTY),
            new ProductEntry("banaan", "Banaan", "groenten-fruit", "stuk",
                    List.of(), List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P7D"),
                    EMPTY),
            new ProductEntry("sinaasappel", "Sinaasappel", "groenten-fruit", "stuk",
                    List.of(), List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P14D"),
                    EMPTY),

            // ── brood, granen & droogwaren ──
            new ProductEntry("brood", "Brood", "brood-granen-droogwaren", "stuk",
                    List.of(new ProductEntry.UnitEntry("sneet", 0.1, "stuk")),
                    List.of("gluten", "sesam"),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P2D", LocationType.IJSKAST, "P7D"),
                    EMPTY),
            new ProductEntry("boterhammen", "Boterhammen", "brood-granen-droogwaren", "stuk",
                    List.of(new ProductEntry.UnitEntry("pakje", 10, "stuk")),
                    List.of("gluten"),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P7D", LocationType.IJSKAST, "P7D"),
                    EMPTY),

            // ── droogwaren + conserven ──
            new ProductEntry("rijst", "Rijst", "brood-granen-droogwaren", "gram",
                    List.of(
                            new ProductEntry.UnitEntry("kopje", 200, "gram"),
                            new ProductEntry.UnitEntry("pak", 1000, "gram")),
                    List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P12M"),
                    EMPTY),
            new ProductEntry("pasta", "Pasta", "brood-granen-droogwaren", "gram",
                    List.of(new ProductEntry.UnitEntry("verpakking", 250, "gram")),
                    List.of("gluten", "eieren"),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P12M"),
                    EMPTY),
            new ProductEntry("olijfolie", "Olijfolie", "conserven-sauzen-kruiden", "ml",
                    List.of(new ProductEntry.UnitEntry("fles", 750, "ml")),
                    List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P24M"),
                    EMPTY),
            new ProductEntry("suiker", "Suiker", "brood-granen-droogwaren", "gram",
                    List.of(new ProductEntry.UnitEntry("pak", 1000, "gram")),
                    List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P36M"),
                    EMPTY),
            new ProductEntry("peper", "Peper", "conserven-sauzen-kruiden", "gram",
                    List.of(),
                    List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P36M"),
                    EMPTY),
            new ProductEntry("zout", "Zout", "conserven-sauzen-kruiden", "gram",
                    List.of(new ProductEntry.UnitEntry("theelepel", 6, "gram")),
                    List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P36M"),
                    EMPTY),
            new ProductEntry("amandelen", "Amandelen", "brood-granen-droogwaren", "gram",
                    List.of(new ProductEntry.UnitEntry("handvol", 30, "gram")),
                    List.of("noten"),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P12M"),
                    EMPTY),

            // ── snacks & zoet ──
            new ProductEntry("chocolade", "Chocolade", "snacks-zoet", "gram",
                    List.of(new ProductEntry.UnitEntry("plankje", 100, "gram")),
                    List.of("melk", "noten"),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P12M"),
                    EMPTY),

            // ── snacks-zoet (v0.1.31) ───────────────────────────────────
            new ProductEntry("koekjes", "Koekjes", "snacks-zoet", "gram",
                    List.of(new ProductEntry.UnitEntry("verpakking", 200, "gram")),
                    List.of("gluten", "melk"),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P6M"),
                    EMPTY),
            new ProductEntry("chips", "Chips", "snacks-zoet", "gram",
                    List.of(new ProductEntry.UnitEntry("zak", 150, "gram")),
                    List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P6M"),
                    EMPTY),

            // ── diepvries (v0.1.31) ─────────────────────────────────────
            new ProductEntry("frieten", "Frieten (diepvries)", "diepvries", "gram",
                    List.of(new ProductEntry.UnitEntry("zak", 1000, "gram")),
                    List.of(),
                    LocationType.DIEPVRIEZER,
                    Map.of(LocationType.DIEPVRIEZER, "P12M", LocationType.IJSKAST, "PT24H"),
                    EMPTY),
            new ProductEntry("diepvriesgroenten", "Groenten (diepvries)", "diepvries", "gram",
                    List.of(new ProductEntry.UnitEntry("zak", 500, "gram")),
                    List.of(),
                    LocationType.DIEPVRIEZER,
                    Map.of(LocationType.DIEPVRIEZER, "P12M", LocationType.IJSKAST, "PT24H"),
                    EMPTY),
            new ProductEntry("ijs", "IJs", "diepvries", "gram",
                    List.of(new ProductEntry.UnitEntry("doos", 500, "gram")),
                    List.of("melk"),
                    LocationType.DIEPVRIEZER,
                    Map.of(LocationType.DIEPVRIEZER, "P12M"),
                    EMPTY),

            // ── dranken (v0.1.31) ───────────────────────────────────────
            new ProductEntry("koffie", "Koffie", "dranken", "gram",
                    List.of(new ProductEntry.UnitEntry("pak", 250, "gram")),
                    List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P24M"),
                    EMPTY),
            new ProductEntry("thee", "Thee", "dranken", "gram",
                    List.of(new ProductEntry.UnitEntry("pakje", 100, "gram")),
                    List.of(),
                    LocationType.KAST,
                    Map.of(LocationType.KAST, "P24M"),
                    EMPTY),
            new ProductEntry("appelsap", "Appelsap", "dranken", "liter",
                    List.of(
                            new ProductEntry.UnitEntry("fles", 1, "liter"),
                            new ProductEntry.UnitEntry("karton", 1, "liter")),
                    List.of("sulfiet"),
                    LocationType.IJSKAST,
                    Map.of(LocationType.IJSKAST, "EXP"),
                    Map.of(LocationType.IJSKAST, "P7D"))
    );
}
