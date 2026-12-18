package be.kitchensync.planning.service;

import be.kitchensync.planning.client.ProfileView;
import be.kitchensync.planning.client.RecipeInfo;

import java.util.Collection;
import java.util.Map;
import java.util.Set;

/**
 * Strikte veiligheidsfilter (API.md §5, v0.1.33, stap 2):
 * veiligheid-voór-keur. Een recept wordt op dag *d* uitgesloten als het
 * <b>één</b> ingrediënt bevat waarvoor — berekend over <b>alle aanwezige</b>
 * profielen die dag (leden én kinderen):
 *
 * <ul>
 *   <li>het product staat op de {@code avoidProducts}-lijst van een van
 *       hen, óf</li>
 *   <li>het product bevat een allergeen dat een van hen als allergie heeft.</li>
 * </ul>
 *
 * <p>Ingrediënt met {@code customName} <b>zonder</b> {@code productId} is
 * niet controleerbaar: het recept blijft <b>wél</b> toegelaten, maar krijgt
 * een {@code warnings}-entry.
 */
public class SafetyService {

    /** True als het recept de strikte filter haalt voor deze aanwezigen. */
    public boolean isSafe(RecipeInfo recipe,
                          Collection<ProfileView> presentProfiles,
                          Map<String, Set<String>> productAllergens) {
        for (RecipeInfo.Ingredient ing : recipe.ingredients()) {
            if (ing.productId() == null) {
                continue; // niet controleerbaar → toegelaten met warning
            }
            for (ProfileView p : presentProfiles) {
                if (p.avoidProductIds().contains(ing.productId())) {
                    return false;
                }
            }
            Set<String> allergens = productAllergens.getOrDefault(ing.productId(), Set.of());
            if (!allergens.isEmpty()) {
                for (ProfileView p : presentProfiles) {
                    for (String a : p.allergens()) {
                        if (allergens.contains(a)) {
                            return false;
                        }
                    }
                }
            }
        }
        return true;
    }

    /** Bevat het recept ingredienten zonder productId (niet controleerbaar)? */
    public boolean hasUnverifiableIngredients(RecipeInfo recipe) {
        return recipe.ingredients().stream()
                .anyMatch(i -> i.productId() == null && i.customName() != null);
    }
}
