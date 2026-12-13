package be.kitchensync.recipe.repository;

import be.kitchensync.recipe.domain.Category;
import org.springframework.data.mongodb.repository.MongoRepository;

public interface CategoryRepository extends MongoRepository<Category, String> {

    boolean existsById(String id);
}
