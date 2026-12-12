package be.kitchensync.recipe.repository;

import be.kitchensync.recipe.domain.Allergen;
import org.springframework.data.mongodb.repository.MongoRepository;

public interface AllergenRepository extends MongoRepository<Allergen, String> {
}
