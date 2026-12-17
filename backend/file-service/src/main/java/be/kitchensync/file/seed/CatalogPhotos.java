package be.kitchensync.file.seed;

import java.awt.Color;
import java.util.List;

/**
 * De 40 producten van de globale productcatalogus (API.md §4), gereduceerd
 * tot wat de foto-seed nodig heeft: de pad-<b>slug</b> (identiek aan de
 * product-slug in recipe-service's {@code ProductCatalog}) + een toonbaar
 * <b>label</b> voor de tegel.
 *
 * <p><b>LET OP (sync):</b> deze slugs moeten 1-op-1 overeenkomen met
 * {@code ProductCatalog.PRODUCTS} in recipe-service — zelfde 40 producten,
 * zelfde slugs. recipe-service slaat per product de {@code photoRef}
 * {@code files/public/catalog/{slug}.png} op; deze seed legt exact op die
 * key een tegel. Beide services testen hun eigen lijst; er is bewust géén
 * gedeelde module (loslopende microservices, AGENTS.md).
 *
 * <p>De tegel-<b>kleur</b> is géén data: die wordt deterministisch uit de
 * slug afgeleid ({@link #colorFor}) zodat er per product een stabiele,
 * onderling verschillende kleur ontstaat zonder 40 handmatige kleuren.
 */
public final class CatalogPhotos {

    private CatalogPhotos() {
    }

    /** Eén catalogusproduct: pad-slug + te tonen label. */
    public record Photo(String slug, String label) {
    }

    public static final List<Photo> PHOTOS = List.of(
            new Photo("melk", "Melk"),
            new Photo("boter", "Boter"),
            new Photo("kaas", "Kaas"),
            new Photo("yoghurt", "Yoghurt"),
            new Photo("room", "Room"),
            new Photo("eieren", "Eieren"),
            new Photo("kipfilet", "Kipfilet"),
            new Photo("biefstuk", "Biefstuk"),
            new Photo("varkensvlees", "Varkensvlees"),
            new Photo("ham", "Ham"),
            new Photo("worst", "Worst"),
            new Photo("zalm", "Zalm"),
            new Photo("kabeljauw", "Kabeljauw"),
            new Photo("tonijn-blik", "Tonijn (blik)"),
            new Photo("aardappelen", "Aardappelen"),
            new Photo("ui", "Ui"),
            new Photo("wortel", "Wortel"),
            new Photo("tomaten", "Tomaten"),
            new Photo("broccoli", "Broccoli"),
            new Photo("appel", "Appel"),
            new Photo("banaan", "Banaan"),
            new Photo("sinaasappel", "Sinaasappel"),
            new Photo("brood", "Brood"),
            new Photo("boterhammen", "Boterhammen"),
            new Photo("rijst", "Rijst"),
            new Photo("pasta", "Pasta"),
            new Photo("olijfolie", "Olijfolie"),
            new Photo("suiker", "Suiker"),
            new Photo("peper", "Peper"),
            new Photo("zout", "Zout"),
            new Photo("amandelen", "Amandelen"),
            new Photo("chocolade", "Chocolade"),
            new Photo("koekjes", "Koekjes"),
            new Photo("chips", "Chips"),
            new Photo("frieten", "Frieten (diepvries)"),
            new Photo("diepvriesgroenten", "Groenten (diepvries)"),
            new Photo("ijs", "IJs"),
            new Photo("koffie", "Koffie"),
            new Photo("thee", "Thee"),
            new Photo("appelsap", "Appelsap")
    );

    /**
     * Deterministische, aangename tegelkleur afgeleid van de slug: de hue
     * loopt over het hele spectrum (uit de hash), saturatie/bright zijn vast
     * zodat de kleur nooit te donker of te vlekkerig uitpakt. Geen
     * {@code Math.random} — dezelfde slug = dezelfde kleur, altijd.
     */
    public static int colorFor(String slug) {
        int hue = Math.floorMod(slug.hashCode(), 360);
        Color c = Color.getHSBColor(hue / 360f, 0.45f, 0.58f);
        return c.getRGB() & 0xFFFFFF;
    }
}
