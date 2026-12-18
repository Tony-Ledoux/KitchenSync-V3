package be.kitchensync.ai.service;

import be.kitchensync.ai.context.HouseholdContext;
import be.kitchensync.ai.context.ProductInfo;
import be.kitchensync.ai.web.ApiException;
import be.kitchensync.ai.web.dto.GenerateRecipeRequest;
import be.kitchensync.ai.web.dto.RecipeProposal;
import org.junit.jupiter.api.Test;

import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/**
 * Unit-tests voor {@link PromptBuilder} + {@link ProposalParser} (API.md §8,
 * v0.1.26): de prompt-opbouw en de parse/validatie van het LLM-antwoord.
 * Geen echte provider of zusterservices — [HouseholdContext] wordt hier
 * direct geconstrueerd.
 *
 * <p>De kernregels die hier gedekt zijn:
 * <ul>
 *   <li>productId moet uit de catalogus komen; onbekend → moet in newProducts;</li>
 *   <li>te-voorkomend allergeen in een bestaand product → <b>weigeren</b> (502);</li>
 *   <li>newProducts krijgt altijd een geldige categorie-id + opslagvoorstel;</li>
 *   <li>onherkenbaar antwoord → 502 LLM_RESPONSE_INVALID, nooit een half voorstel.</li>
 * </ul>
 */
class RecipeGenerationServiceTest {

    private static final String PRODUCT_ID = "11111111-1111-1111-1111-111111111111";
    private static final String CATEGORY_ID = "22222222-2222-2222-2222-222222222222";

    private static HouseholdContext ctx() {
        ProductInfo kaas = new ProductInfo(PRODUCT_ID, "kaas", "gram",
                CATEGORY_ID, List.of("melk"), null);
        ProductInfo appel = new ProductInfo("33333333-3333-3333-3333-333333333333",
                "appel", "stuk", CATEGORY_ID, List.of(), null);
        return new HouseholdContext(
                List.of(kaas, appel),
                List.of("Kipstoofpot"),
                List.of("pinda"),
                List.of(),
                Map.of(CATEGORY_ID, "Zuivel, Kaas & Eieren",
                        "44444444-4444-4444-4444-444444444444", "Groenten & Fruit"),
                Map.of("melk", "melk", "pinda", "pinda"));
    }

    private static String validRecipeJson() {
        return """
                {
                  "name": "Kaasfondue met appel",
                  "description": "Smerig en zoet in één.",
                  "category": "hoofdgerechten",
                  "portions": 2,
                  "prepMinutes": 15,
                  "cookMinutes": 20,
                  "ingredients": [
                    {"productId": "%s", "name": "kaas", "quantity": 200, "unit": "gram"},
                    {"productId": null, "name": "witte wijn", "quantity": 150, "unit": "ml"}
                  ],
                  "steps": ["Ras de kaas.", "Verwarm de fondueketel.", "Serveer met appel."],
                  "newProducts": [
                    {"name": "witte wijn", "unit": "ml",
                     "units": [{"name": "fles", "baseAmount": 750, "baseUnit": "ml"}],
                     "category": "pantry",
                     "allergens": [],
                     "storage": {"preferred": "KAST", "closed": {"KAST": "P1Y"}}}
                  ]
                }
                """.formatted(PRODUCT_ID);
    }

    @Test
    void validProposalIsParsedAndValidated() {
        RecipeProposal p = ProposalParser.parseProposal(validRecipeJson(), ctx());

        assertThat(p.name()).isEqualTo("Kaasfondue met appel");
        assertThat(p.category()).isEqualTo("hoofdgerechten");
        assertThat(p.portions()).isEqualTo(2);
        assertThat(p.ingredients()).hasSize(2);
        assertThat(p.ingredients().get(0).productId()).isEqualTo(PRODUCT_ID);
        assertThat(p.ingredients().get(1).productId()).isNull();
        assertThat(p.newProducts()).hasSize(1);

        RecipeProposal.NewProductProposal np = p.newProducts().get(0);
        assertThat(np.name()).isEqualTo("witte wijn");
        // "pantry" is géén id — de naam-fuzzy moet opvallen op de masterlist-id.
        assertThat(np.category()).isIn(CATEGORY_ID, "44444444-4444-4444-4444-444444444444");
        assertThat(np.allergens()).isEmpty();
        assertThat(np.storage()).isNotNull();
        assertThat(np.storage().preferred()).isEqualTo("KAST");
        assertThat(np.storage().closed()).containsEntry("KAST", "P1Y");
        assertThat(np.units()).hasSize(1);
        assertThat(np.units().get(0).baseAmount()).isEqualTo(750.0);
    }

    @Test
    void unknownProductIdWithoutNewProductEntryIsRejected() {
        String json = """
                {"name":"X","category":"lunch-broodjes","portions":1,"prepMinutes":1,"cookMinutes":1,
                 "ingredients":[{"productId":"99999999-9999-9999-9999-999999999999",
                                 "name":"onbekend","quantity":10,"unit":"gram"}],
                 "steps":[" Stap 1 "],"newProducts":[]}
                """;
        assertThatThrownBy(() -> ProposalParser.parseProposal(json, ctx()))
                .isInstanceOf(ApiException.class)
                .hasMessageContaining("ontbreekt in de productcatalogus");
    }

    @Test
    void ingredientWithAvoidedAllergenIsRejected() {
        // kaas bevat "melk"; "pinda" is te voorkomen → geen clash hier.
        // Maak context met "melk" te voorkomen:
        HouseholdContext strict = new HouseholdContext(
                ctx().products(), ctx().recipeNames(),
                List.of("melk"), List.of(), ctx().categories(), ctx().allergens());
        String json = """
                {"name":"Kaas","category":"lunch-broodjes","portions":1,"prepMinutes":1,"cookMinutes":1,
                 "ingredients":[{"productId":"%s","name":"kaas","quantity":10,"unit":"gram"}],
                 "steps":["Eet op."],"newProducts":[]}
                """.formatted(PRODUCT_ID);
        assertThatThrownBy(() -> ProposalParser.parseProposal(json, strict))
                .isInstanceOf(ApiException.class)
                .satisfies(t -> {
                    ApiException ex = (ApiException) t;
                    assertThat(ex.getCode()).isEqualTo("LLM_RESPONSE_INVALID");
                    assertThat(ex.getMessage()).contains("allergeen");
                });
    }

    @Test
    void unparseableAnswerIsRejected() {
        assertThatThrownBy(() -> ProposalParser.parseProposal("Hier is je recept!", ctx()))
                .isInstanceOf(ApiException.class)
                .satisfies(t -> assertThat(((ApiException) t).getCode()).isEqualTo("LLM_RESPONSE_INVALID"));
    }

    @Test
    void markdownFencedJsonIsAccepted() {
        String json = "```json\n" + validRecipeJson() + "\n```";
        RecipeProposal p = ProposalParser.parseProposal(json, ctx());
        assertThat(p.name()).isEqualTo("Kaasfondue met appel");
    }

    @Test
    void newProductWithoutStorageGetsSensibleDefaults() {
        String json = """
                {"name":"Y","category":"desserts-gebak","portions":2,"prepMinutes":5,"cookMinutes":0,
                 "ingredients":[{"productId":null,"name":"vanille-extract","quantity":10,"unit":"ml"}],
                 "steps":["Voeg toe."],
                 "newProducts":[{"name":"vanille-extract","unit":"ml","category":"niet-bestand"}]}
                """;
        RecipeProposal p = ProposalParser.parseProposal(json, ctx());
        RecipeProposal.NewProductProposal np = p.newProducts().get(0);
        assertThat(np.category()).isIn(CATEGORY_ID, "44444444-4444-4444-4444-444444444444");
        assertThat(np.storage()).isNotNull();
        assertThat(np.storage().preferred()).isEqualTo("KAST");
        assertThat(np.storage().closed()).containsEntry("KAST", "P30D");
    }

    @Test
    void emptyStepsAreRejected() {
        String json = """
                {"name":"Z","portions":1,"prepMinutes":1,"cookMinutes":1,
                 "ingredients":[{"productId":"%s","name":"kaas","quantity":1,"unit":"gram"}],
                 "steps":[],"newProducts":[]}
                """.formatted(PRODUCT_ID);
        assertThatThrownBy(() -> ProposalParser.parseProposal(json, ctx()))
                .isInstanceOf(ApiException.class)
                .hasMessageContaining("bereidingsstappen");
    }

    @Test
    void promptContainsDietRestrictionsAndAvoidedProducts() {
        HouseholdContext strict = new HouseholdContext(
                ctx().products(), List.of(),
                List.of("pinda"), List.of("kaas"), ctx().categories(), ctx().allergens());
        String prompt = PromptBuilder.buildUserPrompt(
                new GenerateRecipeRequest("vlot iets", "lunch-broodjes", 2), strict);

        assertThat(prompt).contains("pinda");
        assertThat(prompt).contains("kaas");
        assertThat(prompt).contains(PRODUCT_ID);
        assertThat(prompt).doesNotContain("Kipstoofpot"); // leeg hier → afwezig
        assertThat(prompt).contains("Vermijd strikt");
    }

    @Test
    void promptWithNoRestrictionsSaysSoExplicitly() {
        HouseholdContext onbeperkt = new HouseholdContext(
                ctx().products(), List.of(),
                List.of(), List.of(), ctx().categories(), ctx().allergens());
        String prompt = PromptBuilder.buildUserPrompt(
                new GenerateRecipeRequest(null, null, null), onbeperkt);
        assertThat(prompt).contains("allergenen: (geen bekend)");
        assertThat(prompt).contains("producten: (geen bekend)");
        assertThat(prompt).contains("geen specifieke wensen");
    }
}
