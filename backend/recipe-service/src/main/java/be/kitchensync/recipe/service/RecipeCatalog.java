package be.kitchensync.recipe.service;

import java.util.List;
import java.util.UUID;

/**
 * Canonieke globale receptencatalogus (API.md §4, "ge-seed: 4 recepten").
 * Deze klasse is de <b>enige</b> bron voor de recepten-seed (zelfde
 * conventie als {@link ProductCatalog} voor de 30 producten en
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
                    "hoofdmaaltijd",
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
                    "hoofdmaaltijd",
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
                    "hoofdmaaltijd",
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
                    "dessert",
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
                    ))
    );
}
