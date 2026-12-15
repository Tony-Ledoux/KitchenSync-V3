package be.kitchensync.file.seed;

import java.util.List;

/**
 * De 4 recepten van de globale receptencatalogus (API.md §4), gereduceerd
 * tot wat de foto-seed nodig heeft: de pad-<b>slug</b> (identiek aan de
 * recept-slug in recipe-service's {@code RecipeCatalog}) + een toonbaar
 * <b>label</b> voor de tegel-fallback.
 *
 * <p><b>LET OP (sync):</b> deze slugs moeten 1-op-1 overeenkomen met
 * {@code RecipeCatalog.RECIPES} in recipe-service — zelfde 4 recepten,
 * zelfde slugs. recipe-service slaat per recept de {@code photoRef}
 * {@code files/public/recipes/{slug}.png} op; deze seed legt exact op die
 * key een afbeelding (zelfde conventie als {@link CatalogPhotos}).
 *
 * <p><b>Bron van de bytes:</b> eerst een gegenereerde afbeelding op de
 * classpath ({@code seed/recipes/{slug}.png} — lokale Qwen-Image-gen,
 * in de repo opgenomen zodat elke omgeving identieke foto's krijgt);
 * ontbreekt die (bijv. uitgesneden build), dan valt de seed terug op
 * een deterministische tegel via {@link PngGenerator}.
 */
public final class RecipePhotos {

    private RecipePhotos() {
    }

    /** Eén seed-recept: pad-slug + te tonen label. */
    public record Photo(String slug, String label) {
    }

    public static final List<Photo> PHOTOS = List.of(
            new Photo("kipstoofpot", "Kipstoofpot"),
            new Photo("pasta-tomaten-kaas", "Pasta in tomaten-kaas"),
            new Photo("gebakten-zalm-met-groenten", "Gebakte zalm met groenten"),
            new Photo("appeltaart-met-amandelen", "Appeltaart met amandelen")
    );

    /** Classpath-pad van de gegenereerde afbeelding voor een slug. */
    public static String resourceFor(String slug) {
        return "seed/recipes/" + slug + ".png";
    }
}
