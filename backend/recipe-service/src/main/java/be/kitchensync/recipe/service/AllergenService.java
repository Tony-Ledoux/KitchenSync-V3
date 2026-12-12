package be.kitchensync.recipe.service;

import be.kitchensync.recipe.domain.Allergen;
import be.kitchensync.recipe.repository.AllergenRepository;
import be.kitchensync.recipe.web.dto.AllergenDto;
import org.springframework.data.domain.Sort;
import org.springframework.stereotype.Service;

import java.util.ArrayList;
import java.util.List;

/**
 * Allergen-masterlist (API.md §4): alleen-lezen voor alle geauthenticeerde
 * gebruikers — er is geen tenant-begrip (globale, ge-seede lijst).
 */
@Service
public class AllergenService {

    private final AllergenRepository repository;

    public AllergenService(AllergenRepository repository) {
        this.repository = repository;
    }

    public List<AllergenDto> list() {
        List<Allergen> all = new ArrayList<>(repository.findAll(Sort.by("order").ascending()));
        return all.stream().map(AllergenDto::from).toList();
    }
}
