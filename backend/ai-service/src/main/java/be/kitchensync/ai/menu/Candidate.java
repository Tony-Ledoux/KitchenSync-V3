package be.kitchensync.ai.menu;

import java.util.List;

/**
 * Eén kandidaat-recept uit de planning-service (API.md §5, intern
 * {@code RankedRecipe}): de planning-service garandeert dat het <b>veilig</b>
 * is voor de aanwezige profielen van die dag (strikte filter op allergenen +
 * te-voorkomende producten). {@code score} = gewogen rating-gemiddelde
 * (verjaardag ×2); {@code null} = geen enkele aanwezige heeft gerateerd
 * (neutraal).
 */
public record Candidate(
        String recipeId,
        String name,
        Double score,
        List<String> warnings
) {
}
