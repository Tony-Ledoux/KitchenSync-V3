package be.kitchensync.recipe.repository;

import be.kitchensync.recipe.domain.Recipe;
import org.springframework.data.mongodb.repository.MongoRepository;

public interface RecipeRepository extends MongoRepository<Recipe, String> {
}
