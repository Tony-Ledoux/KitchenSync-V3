package be.kitchensync.recipe.service;

import java.util.List;

/**
 * Canonieke EU-14 allergenlijst (Verordening (EU) nr. 1169/2012, bijlage II)
 * in Nederlandse weergavenaam + voorbeelden voor de app-tooltip.
 * Deze klasse is de <b>enige</b> bron voor de seed (API.md §4: "ge-seed: EU-14").
 */
public final class AllergenCatalog {

    /** Eén allergene: {@code id} = stabiele slug, {@code examples} = tooltip-voorbeelden. */
    public record Entry(int order, String id, String name, List<String> examples) {
    }

    public static final List<Entry> EU14 = List.of(
            new Entry(1, "gluten", "Gluten (vrije gluten)",
                    List.of("Tarwe", "Gerst", "Rogge", "Haver", "Brood", "Pasta")),
            new Entry(2, "kreeftachtigen", "Kreeftachtigen",
                    List.of("Garnalen", "Krab", "Kreeft", "Langoustine")),
            new Entry(3, "eieren", "Eieren",
                    List.of("Eiwit", "Eidoor", "Mayonaise", "Merengue")),
            new Entry(4, "vis", "Vis",
                    List.of("Forel", "Zalm", "Kabeljauw", "Tonijn", "Anchovis")),
            new Entry(5, "pinda", "Pinda",
                    List.of("Pindakaas", "Pindaolie", "Pindanoten")),
            new Entry(6, "soja", "Soja",
                    List.of("Tofu", "Sojasaus", "Sojamelk", "Edamame")),
            new Entry(7, "melk", "Melk (incl. lactose)",
                    List.of("Boter", "Kaas", "Whey", "Room", "Lactose")),
            new Entry(8, "noten", "Noten",
                    List.of("Amandel", "Hazelnoot", "Cashew", "Walnoot",
                            "Macadamia", "Pecannoot", "Pistache",
                            "Paranoot", "Praline")),
            new Entry(9, "selderij", "Selderij",
                    List.of("Selderijstelen", "Selderijzaad", "Selderijblad")),
            new Entry(10, "mosterd", "Mosterd",
                    List.of("Mosterdsaus", "Mosterdzaad", "Dijon")),
            new Entry(11, "sesam", "Sesam",
                    List.of("Sesamzaad", "Tahini", "Halva", "Sesamolie")),
            new Entry(12, "sulfiet", "Sulfiet (sulfuur dioxide)",
                    List.of("Zwavel dioxide (SO₂)", "Sulfiet", "Droog fruit")),
            new Entry(13, "lupine", "Lupine",
                    List.of("Lupinemeel", "Lupineboter")),
            new Entry(14, "schelpdieren", "Schelpdieren",
                    List.of("Mosselen", "Oesters", "Sint-Jakobsschelp", "Inktvis"))
    );

    private AllergenCatalog() {
    }
}
