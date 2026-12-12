package be.kitchensync.recipe.web.dto;

import be.kitchensync.recipe.domain.Allergen;

import java.util.List;

/**
 * API-retour voor één allergene (API.md §4):
 * {@code {id, name, examples[]}} — {@code examples} toont de app als tooltip.
 */
public record AllergenDto(String id, String name, List<String> examples) {

    public static AllergenDto from(Allergen a) {
        return new AllergenDto(a.getId(), a.getName(), List.copyOf(a.getExamples()));
    }
}
