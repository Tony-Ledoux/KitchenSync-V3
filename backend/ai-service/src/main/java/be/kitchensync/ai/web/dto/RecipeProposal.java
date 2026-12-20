package be.kitchensync.ai.web.dto;

import java.util.List;
import java.util.Map;

/**
 * Voorstel voor een nieuw recept (API.md §8, v0.1.26) — het retour van
 * {@code POST /ai/generate-recipe}.
 *
 * <p><b>Alleen een voorstel</b>: de service bewaart niets. De app toont
 * het voorstel en pas nadat de gebruiker het expliciet goedkeurt wordt
 * het opgeslagen via {@code POST /recipes} (API.md §4).
 *
 * <p>Inhoudsregels (server-side gevalideerd, v0.1.26):
 * <ul>
 *   <li>{@code ingredients[].productId} is een id uit de huishoudens-
 *       productcatalogus, of {@code null} — dan <b>moet</b> de naam
 *       exact overeenkomen met één {@code newProducts[]} entry;</li>
 *   <li>{@code newProducts[]} = producten die het huishouden (nog) niet
 *       heeft, <b>met</b> een voorstel voor opslagregels
 *       ({@code storage}) + categorie + allergenen, zodat de app ze bij
 *       goedkeuring kan aanmaken via {@code POST /recipes/products};</li>
 *   <li>geen van de te-voorkomende allergenen (leden + kinderen,
 *       API.md §3) mag in een ingrediënt zitten — de service weigert
 *       anders met {@code 502 LLM_RESPONSE_INVALID}.</li>
 * </ul>
 */
public record RecipeProposal(
        String name,
        String description,
        /** Recept-categorie (ontbijt-brunch | lunch-broodjes | voorgerechten-hapjes |
         *  soepen-salades | hoofdgerechten | bijgerechten-sauzen | desserts-gebak |
         *  dranken-smoothies) of {@code null}. */
        String category,
        int portions,
        int prepMinutes,
        int cookMinutes,
        List<IngredientProposal> ingredients,
        List<String> steps,
        /** Nieuwe producten (niet in de catalogus) + hun opslagvoorstel. */
        List<NewProductProposal> newProducts
) {

    /** Ingrediënt: bestaand product ({@code productId}) óf nieuw (naam → newProducts). */
    public record IngredientProposal(
            String productId,
            String name,
            double quantity,
            String unit
    ) {
    }

    /**
     * Productvoorstel voor {@code POST /recipes/products} (API.md §4):
     * alle verplichte velden ingevuld (naam, categorie, eenheid) +
     * het opslagvoorstel ({@code storage}).
     */
    public record NewProductProposal(
            String name,
            String unit,
            List<UnitProposal> units,
            /** Productcategorie-id (UUID uit de productcategorie-masterlist). */
            String category,
            /** EU-14-slugs (maximaal 14). */
            List<String> allergens,
            StorageProposal storage
    ) {
    }

    /** Eenheidsoptie met conversie naar de basis-eenheid. */
    public record UnitProposal(String name, double baseAmount, String baseUnit) {
    }

    /** Opslagregels (API.md §4 {@code Product.storage}): locatietype → duur. */
    public record StorageProposal(
            /** KAST | IJSKAST | DIEPVRIEZER | ANDER. */
            String preferred,
            /** Gesloten: locatietype → "EXP" of ISO-8601-duration (bv. P30D). */
            Map<String, String> closed,
            /** Open: locatietype → ISO-8601-duration; {@code null} = géén open-toestand. */
            Map<String, String> open
    ) {
    }
}
