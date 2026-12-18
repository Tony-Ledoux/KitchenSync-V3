package be.kitchensync.planning.service;

import be.kitchensync.planning.client.ProfileView;
import be.kitchensync.planning.client.RecipeInfo;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.Set;

import static org.assertj.core.api.Assertions.assertThat;

/** Strikte veiligheidsfilter (API.md §5, v0.1.33) — pure unit-tests. */
class SafetyServiceTest {

    private final SafetyService safety = new SafetyService();

    private static ProfileView profile(String id, Set<String> allergens, Set<String> avoid) {
        return new ProfileView(id, "N", LocalDate.of(1990, 1, 1), allergens, avoid);
    }

    private static RecipeInfo recipe(String id, RecipeInfo.Ingredient... ingredients) {
        return new RecipeInfo(id, "Naam " + id, "hoofdgerechten", List.of(ingredients));
    }

    private static RecipeInfo.Ingredient ing(String productId, String customName) {
        // Hoeveelheid/eenheid zijn voor de veiligheidsfilter irrelevant.
        return new RecipeInfo.Ingredient(productId, customName, 1, "stuk");
    }

    @Test
    void receptMetVeiligProductIsToegelaten() {
        var p = profile("u-1", Set.of("gluten"), Set.of("prod-vlees"));
        var r = recipe("r-1", ing("prod-kip", null));
        assertThat(safety.isSafe(r, List.of(p), Map.of())).isTrue();
    }

    @Test
    void productOpAvoidLijstVanEenAanwezigeUitsluitRecept() {
        var p = profile("u-1", Set.of(), Set.of("prod-pesto"));
        var r = recipe("r-1", ing("prod-kip", null), ing("prod-pesto", null));
        assertThat(safety.isSafe(r, List.of(p), Map.of())).isFalse();
    }

    @Test
    void allergieOpProductAllergeenUitsluitRecept() {
        var p = profile("c-1", Set.of("noten"), Set.of());
        var r = recipe("r-1", ing("prod-noten", null));
        assertThat(safety.isSafe(r, List.of(p), Map.of("prod-noten", Set.of("noten")))).isFalse();
    }

    @Test
    void afwezigeProfielTeltNietMee() {
        // Finn heeft een noot-allergie, maar staat op die dag afwezig →
        // de noten-stoofpot is veilig voor Tom + Sara.
        var tom = profile("u-1", Set.of("gluten"), Set.of());
        var sara = profile("u-2", Set.of(), Set.of());
        var r = recipe("r-1", ing("prod-noten", null));
        assertThat(safety.isSafe(r, List.of(tom, sara),
                Map.of("prod-noten", Set.of("noten")))).isTrue();
    }

    @Test
    void customNameZonderProductIdIsToegelatenMetWarning() {
        var p = profile("u-1", Set.of("gluten"), Set.of("prod-kip"));
        var r = recipe("r-1", ing(null, "verse kruiden"));
        assertThat(safety.isSafe(r, List.of(p), Map.of())).isTrue();
        assertThat(safety.hasUnverifiableIngredients(r)).isTrue();
    }

    @Test
    void receptZonderOnbekendeIngredientenGeenWarning() {
        var r = recipe("r-1", ing("prod-kip", null));
        assertThat(safety.hasUnverifiableIngredients(r)).isFalse();
    }
}
