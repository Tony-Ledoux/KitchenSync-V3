package be.kitchensync.planning.service;

import be.kitchensync.planning.client.ProfileView;
import be.kitchensync.planning.client.Rating;
import be.kitchensync.planning.client.RecipeInfo;

import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * De volledige "generator-context" van één weekmenu-aanvraag
 * (API.md §5, v0.1.33): alle profielen, alle kandidaat-recepten
 * (eigen + globale catalogus), de product-allergenen en de ratings —
 * één keer opgehaald, verder puur in geheugen bewerkt.
 */
public record MenuContext(
        List<ProfileView> profiles,
        List<RecipeInfo> recipes,
        Map<String, Set<String>> productAllergens,
        Map<String, List<Rating>> ratings
) {
    /** Recept-categorie-slug voor desserts (API.md §4). */
    public static final String DESSERT_CATEGORY = "desserts-gebak";
}
