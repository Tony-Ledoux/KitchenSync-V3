package be.kitchensync.recipe.service;

import be.kitchensync.recipe.domain.Category;
import be.kitchensync.recipe.repository.CategoryRepository;
import be.kitchensync.recipe.web.dto.CategoryDto;
import org.springframework.data.domain.Sort;
import org.springframework.stereotype.Service;

import java.util.List;

/**
 * Productcategorieën (API.md §4): globale, ge-seedde masterlist —
 * alleen-lezen voor alle geauthenticeerde gebruikers (geen tenant-begrip).
 */
@Service
public class CategoryService {

    private final CategoryRepository repository;

    public CategoryService(CategoryRepository repository) {
        this.repository = repository;
    }

    public List<CategoryDto> list() {
        List<Category> all = repository.findAll(Sort.by("order").ascending());
        return all.stream().map(CategoryDto::from).toList();
    }
}
