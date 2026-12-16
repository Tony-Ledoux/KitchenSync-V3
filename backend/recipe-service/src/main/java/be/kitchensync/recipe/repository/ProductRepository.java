package be.kitchensync.recipe.repository;

import be.kitchensync.recipe.domain.Product;
import org.springframework.data.mongodb.repository.MongoRepository;

import java.util.Optional;

public interface ProductRepository extends MongoRepository<Product, String>, ProductQuery {

    Optional<Product> findByHouseholdIdIsNullAndName(String name);
}
