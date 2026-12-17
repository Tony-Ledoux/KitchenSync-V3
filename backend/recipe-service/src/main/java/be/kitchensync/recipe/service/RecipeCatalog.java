package be.kitchensync.recipe.service;

import java.util.List;
import java.util.UUID;

/**
 * Canonieke globale receptencatalogus (API.md §4, "ge-seed: 4 recepten").
 * Deze klasse is de <b>enige</b> bron voor de recepten-seed (zelfde
 * conventie als {@link ProductCatalog} voor de 32 producten en
 * {@link AllergenCatalog} voor de EU-14).
 *
 * <p>Bepaaldheid: globale recepten krijgen een <b>name-based UUID (v3)</b>
 * afgeleid van een interne {@code slug} — deterministisch over omgevingen
 * en herhaalbaar (zelfde rationale als de product- en allergen-slugs, maar
 * in UUID-vorm conform API.md §1).
 *
 * <p>Ingrediënten refereren uitsluitend naar ge-seedde catalogus-producten
 * (de product-UUID komt uit {@link ProductCatalog#idFor} op basis van de
 * product-slug) — zo sluiten de globale recepten aan op wat de app
 * daadwerkelijk kan voorraadbeheren.
 *
 * <p>Foto's: de seed slaat per recept één {@code photoRef} op op
 * {@code files/public/recipes/{slug}.png} — exact de key waar
 * file-service de bijbehorende (gegenereerde) afbeelding op legt (zie
 * {@code be.kitchensync.file.seed.RecipePhotoSeed}).
 */
public final class RecipeCatalog {

    private RecipeCatalog() {
    }

    /** Deterministische name-based UUID (v3) voor een interne recept-slug. */
    public static UUID idFor(String slug) {
        return UUID.nameUUIDFromBytes(("kitchensync:recipe:" + slug).getBytes(java.nio.charset.StandardCharsets.UTF_8));
    }

    /**
     * Ingrediënt in een seed-recept: een ge-seed product (op
     * {@link ProductCatalog}-slug) + hoeveelheid + eenheid.
     */
    public record IngredientEntry(String productSlug, double quantity, String unit) {
    }

    /**
     * Eén globaal recept. {@code slug} is de interne, stabiele key (geen
     * API-expositie); {@code ingredients} in invoergewenste volgorde;
     * {@code steps} in uitvoervolgorde.
     */
    public record RecipeEntry(
            String slug,
            String name,
            String description,
            String category,
            int portions,
            int prepMinutes,
            int cookMinutes,
            List<IngredientEntry> ingredients,
            List<String> steps
    ) {
    }

    /** De file-ref die de seed per recept opslaat (en file-service vult). */
    public static String photoRefFor(String slug) {
        return "files/public/recipes/" + slug + ".png";
    }

    public static final List<RecipeEntry> RECIPES = List.of(
            new RecipeEntry(
                    "kipstoofpot",
                    "Kipstoofpot",
                    "Tranquille zondagmaaltijd: gepaneerd kipfilet, gestoofd "
                            + "met ui, wortel en aardappelen.",
                    "hoofdgerechten",
                    4, 20, 90,
                    List.of(
                            new IngredientEntry("kipfilet", 800, "gram"),
                            new IngredientEntry("aardappelen", 1000, "gram"),
                            new IngredientEntry("ui", 2, "stuk"),
                            new IngredientEntry("wortel", 2, "stuk"),
                            new IngredientEntry("boter", 50, "gram"),
                            new IngredientEntry("olijfolie", 20, "ml")
                    ),
                    List.of(
                            "Snijd de kipfilet in blokjes en paner ze kort in een koekenpan.",
                            "Voeg de in blokjes gesneden aardappelen, ui en wortel toe en roer goed door.",
                            "Giet 1 liter water aan, breng aan de kook en stoof 90 minuten op laag vuur.",
                            "Breng op smaak met peper en zout en serveer met een flink klontje boter."
                    )),
            new RecipeEntry(
                    "pasta-tomaten-kaas",
                    "Pasta in tomaten-kaas",
                    "Snel weekdags gerecht: verse tomaten, ui en geschepte "
                            + "kaas over de verse pasta.",
                    "hoofdgerechten",
                    4, 15, 30,
                    List.of(
                            new IngredientEntry("pasta", 500, "gram"),
                            new IngredientEntry("tomaten", 4, "stuk"),
                            new IngredientEntry("ui", 1, "stuk"),
                            new IngredientEntry("kaas", 100, "gram"),
                            new IngredientEntry("olijfolie", 30, "ml")
                    ),
                    List.of(
                            "Kook de pasta in ruim gezouten water tot net al dente.",
                            "Schenk de tomaten en de in reepjes gesneden ui in een brede pan met olijfolie en laat 10 minuten prutsen.",
                            "Meng de afgegoten pasta door de saus, bestrooi met geschepte kaas en serveer direct."
                    )),
            new RecipeEntry(
                    "gebakten-zalm-met-groenten",
                    "Gebakte zalm met groenten",
                    "Lekker vet: zalmfilet in de koekenpan, met gekookte "
                            + "aardappelen en gestoomde broccoli.",
                    "hoofdgerechten",
                    2, 15, 35,
                    List.of(
                            new IngredientEntry("zalm", 400, "gram"),
                            new IngredientEntry("aardappelen", 800, "gram"),
                            new IngredientEntry("broccoli", 1, "stuk"),
                            new IngredientEntry("ui", 1, "stuk"),
                            new IngredientEntry("boter", 50, "gram")
                    ),
                    List.of(
                            "Bak de zalmfilet 4 minuten per kant in boter, huid zijden naar beneden.",
                            "Kook de aardappelen gaar in ruim water en stoom de broccoli in de laatste 5 minuten.",
                            "Schenk de in ringen gesneden ui goudbruin in boter.",
                            "Serveer de zalm met de groenten, de gebakken ui en een snufje zeezout."
                    )),
            new RecipeEntry(
                    "appeltaart-met-amandelen",
                    "Appeltaart met amandelen",
                    "Klassieker: gouden appeljes op een zachte basis, "
                            + "bestrooid met amandelspietjes.",
                    "desserts-gebak",
                    8, 30, 60,
                    List.of(
                            new IngredientEntry("appel", 1200, "gram"),
                            new IngredientEntry("suiker", 200, "gram"),
                            new IngredientEntry("boter", 150, "gram"),
                            new IngredientEntry("eieren", 3, "stuk"),
                            new IngredientEntry("amandelen", 50, "gram"),
                            new IngredientEntry("room", 100, "ml")
                    ),
                    List.of(
                            "Klik de suiker met de boter, voeg de eieren en de room toe en roer tot een gladde basis.",
                            "Schenk de basis uit in een ovenschotel en druk hem plat.",
                            "Schenk de appels in schijfjes en leg ze in een cirkel over de basis.",
                            "Bestrooi met geraspte amandelen en bak 60 minuten op 180 graden tot goudbruin."
                    )),

            // ── v0.1.31: één recept per nieuwe hoofdcategorie, zodat alle
            //    8 recept-categorieën in de seed gevuld zijn. Ingrediënten
            //    uitsluitend uit de catalogus (zelfde conventie als hierboven);
            //    foto's via file-service' RecipePhotoSeed (zelfde slugs). ──
            new RecipeEntry(
                    "garnituurtje",
                    "Garnituurtje",
                    "Het klassieke Nederlandse ontbijt: een ei op een "
                            + "boterham, met plakjes ham eronder.",
                    "ontbijt-brunch",
                    2, 10, 5,
                    List.of(
                            new IngredientEntry("eieren", 2, "stuk"),
                            new IngredientEntry("boterhammen", 2, "stuk"),
                            new IngredientEntry("ham", 80, "gram"),
                            new IngredientEntry("boter", 30, "gram"),
                            new IngredientEntry("zout", 3, "gram"),
                            new IngredientEntry("peper", 1, "gram")
                    ),
                    List.of(
                            "Fritueer een ei per persoon in een koekenpan met een flinke snufje boter.",
                            "Bestrijk de boterhammen licht met boter en leg de plakjes ham erop.",
                            "Leg het ei op het broodje, strooi er een snufje zout en peper over en serveer warm."
                    )),
            new RecipeEntry(
                    "ham-kaas-broodjes",
                    "Ham-kaasbroodjes",
                    "Eenvoudig en lekker: belegde broodjes met ham, kaas, "
                            + "verse tomaten en een ringetje ui.",
                    "lunch-broodjes",
                    2, 10, 0,
                    List.of(
                            new IngredientEntry("boterhammen", 4, "stuk"),
                            new IngredientEntry("ham", 100, "gram"),
                            new IngredientEntry("kaas", 100, "gram"),
                            new IngredientEntry("tomaten", 2, "stuk"),
                            new IngredientEntry("ui", 1, "stuk")
                    ),
                    List.of(
                            "Snijd de tomaten in plakjes en de ui in dunne ringen.",
                            "Leg op elk broodje een plak ham, een reepje kaas, tomaat en ui.",
                            "Dek af met de tweede boterham en snijd het broodje schuin door."
                    )),
            new RecipeEntry(
                    "bruschetta-met-tomaten",
                    "Bruschetta met tomaten",
                    "Geroosterd brood met een vers tomatenmengsel en "
                            + "plakjes kaas erover.",
                    "voorgerechten-hapjes",
                    4, 15, 10,
                    List.of(
                            new IngredientEntry("brood", 6, "stuk"),
                            new IngredientEntry("tomaten", 4, "stuk"),
                            new IngredientEntry("ui", 1, "stuk"),
                            new IngredientEntry("kaas", 50, "gram"),
                            new IngredientEntry("olijfolie", 30, "ml"),
                            new IngredientEntry("zout", 3, "gram")
                    ),
                    List.of(
                            "Snijd de tomaten in blokjes en de ui in fijne ringen; meng met de olijfolie en een snufje zout.",
                            "Rooster de broodplaten in de oven of op de grill tot licht goudbruin.",
                            "Leg het tomatenmengsel op het brood, leg de plakjes kaas erover en serveer direct."
                    )),
            new RecipeEntry(
                    "tomatensoep-met-room",
                    "Tomatensoep met room",
                    "Gekookte tomaten met aardappelen, gebonden met een "
                            + "scheutje room — romig en snel.",
                    "soepen-salades",
                    4, 10, 30,
                    List.of(
                            new IngredientEntry("tomaten", 6, "stuk"),
                            new IngredientEntry("ui", 1, "stuk"),
                            new IngredientEntry("aardappelen", 300, "gram"),
                            new IngredientEntry("room", 100, "ml"),
                            new IngredientEntry("olijfolie", 30, "ml"),
                            new IngredientEntry("zout", 4, "gram")
                    ),
                    List.of(
                            "Snijd de ui fijn en fruit hem in de olijfolie tot glazig.",
                            "Snijd de tomaten in kwartjes en de aardappelen in blokjes; voeg toe en giet 500 ml water aan.",
                            "Kook 25 minuten tot alles gaar is, mix de soep glad en breng op smaak met zout.",
                            "Klop er bij het serveren een scheutje room door."
                    )),
            new RecipeEntry(
                    "geroosterde-groenten",
                    "Geroosterde groenten",
                    "Broccoli, wortel en tomaten uit de oven: het klassieke "
                            + "bijgerecht dat overal past.",
                    "bijgerechten-sauzen",
                    4, 10, 25,
                    List.of(
                            new IngredientEntry("broccoli", 1, "stuk"),
                            new IngredientEntry("wortel", 2, "stuk"),
                            new IngredientEntry("tomaten", 2, "stuk"),
                            new IngredientEntry("olijfolie", 40, "ml"),
                            new IngredientEntry("zout", 3, "gram"),
                            new IngredientEntry("peper", 1, "gram")
                    ),
                    List.of(
                            "Snijd de broccoli in roosjes, de wortel in schijven en de tomaten in kwartjes.",
                            "Schep de groenten in een ovenschaal met olijfolie, zout en peper.",
                            "Rooster 20-25 minuten op 200 graden, schud de schaal halverwege, en serveer warm."
                    )),
            new RecipeEntry(
                    "banaan-yoghurt-smoothie",
                    "Banaan-yoghurt smoothie",
                    "Vijf minuten en klaar: banaan en appel met yoghurt en "
                            + "melk tot een vlot ontbijt of tussendoortje.",
                    "dranken-smoothies",
                    2, 5, 0,
                    List.of(
                            new IngredientEntry("banaan", 2, "stuk"),
                            new IngredientEntry("appel", 1, "stuk"),
                            new IngredientEntry("yoghurt", 2, "stuk"),
                            new IngredientEntry("melk", 0.4, "liter")
                    ),
                    List.of(
                            "Pel de banaan en snijd hem in stukjes; snijd de appel in blokken (schil mag blijven).",
                            "Doe alles in de blender met de yoghurt en de melk.",
                            "Mix 30 seconden tot glad en serveer direct in een glas."
                    ))
    );
}
