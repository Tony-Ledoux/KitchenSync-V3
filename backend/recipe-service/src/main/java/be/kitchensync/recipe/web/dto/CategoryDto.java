package be.kitchensync.recipe.web.dto;

import be.kitchensync.recipe.domain.Category;

/**
 * API-retour voor één productcategorie (API.md §4):
 * {@code {id, name}}. De app filtert op id, toont name.
 */
public record CategoryDto(String id, String name) {

    public static CategoryDto from(Category c) {
        return new CategoryDto(c.getId(), c.getName());
    }
}
