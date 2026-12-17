package be.kitchensync.recipe.repository;

import be.kitchensync.recipe.domain.RecipeRating;
import org.springframework.data.mongodb.repository.MongoRepository;

import java.util.List;
import java.util.Optional;

public interface RecipeRatingRepository extends MongoRepository<RecipeRating, String> {

    Optional<RecipeRating> findByHouseholdIdAndRecipeIdAndProfileId(
            String householdId, String recipeId, String profileId);

    List<RecipeRating> findByHouseholdIdAndRecipeId(String householdId, String recipeId);

    /** Batch-lookup voor paginages (één query in plaats van per recept). */
    List<RecipeRating> findByHouseholdIdAndRecipeIdIn(String householdId, List<String> recipeIds);
}
