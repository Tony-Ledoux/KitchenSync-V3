package be.kitchensync.recipe.web;

import be.kitchensync.recipe.service.CategoryService;
import be.kitchensync.recipe.web.dto.CategoryDto;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

/**
 * Productcategorieën (API.md §4): globale masterlist voor UI-filters.
 *
 * <p>Vereist een geldige sessie ({@code (auth)}): zonder {@code X-User-Id} →
 * 401 UNAUTHENTICATED (zelfde conventie als {@code /recipes/allergens}).
 */
@RestController
public class ProductCategoriesController {

    private final CategoryService service;

    public ProductCategoriesController(CategoryService service) {
        this.service = service;
    }

    @GetMapping("/recipes/product-categories")
    public List<CategoryDto> categories(@RequestHeader("X-User-Id") String userId) {
        return service.list();
    }
}
