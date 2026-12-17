package be.kitchensync.recipe.service;

import be.kitchensync.recipe.domain.Recipe;
import be.kitchensync.recipe.repository.RecipeRepository;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.stereotype.Component;

import java.time.Instant;
import java.util.List;

/**
 * Seedt bij opstarten de globale receptencatalogus (API.md §4: "ge-seed:
 * 10 recepten"). Idempotent (zelfde conventie als {@link ProductSeed}):
 * alleen ontbrekende documenten worden aangemaakt; bestaande (eventueel
 * aangepaste) blijven onaangetast.
 *
 * <p>Alle recepten zijn <b>globaal</b> ({@code householdId == null}):
 * alleen-lezen voor de app (PATCH/DELETE → 404); géén fork-mogelijkheid
 * (v0.1.31: fork-actie verwijderd). Ingrediënten verwijzen uitsluitend
 * naar ge-seedde catalogus-producten (zodat "plan & boodschappen" ze
 * direct kan opnemen in de voorraad).
 *
 * <p>De foto-refs ({@code files/public/recipes/{slug}.png}) vullen zich
 * via file-service's {@code RecipePhotoSeed} op dezelfde keys.
 */
@Component
public class RecipeSeed implements ApplicationRunner {

    private static final Logger log = LoggerFactory.getLogger(RecipeSeed.class);

    private final RecipeRepository recipeRepository;

    public RecipeSeed(RecipeRepository recipeRepository) {
        this.recipeRepository = recipeRepository;
    }

    @Override
    public void run(ApplicationArguments args) {
        int created = 0;
        for (RecipeCatalog.RecipeEntry entry : RecipeCatalog.RECIPES) {
            String id = RecipeCatalog.idFor(entry.slug()).toString();
            if (recipeRepository.findById(id).isPresent()) {
                continue;
            }
            Recipe recipe = toDomain(entry);
            recipe.setId(id);
            recipeRepository.save(recipe);
            created++;
        }
        log.info("Receptencatalogus: {} recept(en) aangemaakt (totaal {})",
                created, RecipeCatalog.RECIPES.size());
    }

    private Recipe toDomain(RecipeCatalog.RecipeEntry entry) {
        Recipe r = new Recipe();
        r.setHouseholdId(null); // globaal
        r.setName(entry.name());
        r.setDescription(entry.description());
        r.setCategory(be.kitchensync.recipe.domain.RecipeCategory.isValid(entry.category())
                ? be.kitchensync.recipe.domain.RecipeCategory.normalize(entry.category())
                : null);
        r.setPortions(entry.portions());
        r.setPrepMinutes(entry.prepMinutes());
        r.setCookMinutes(entry.cookMinutes());
        r.setIngredients(entry.ingredients().stream().map(i ->
                new Recipe.Ingredient(
                        ProductCatalog.idFor(i.productSlug()).toString(),
                        null,
                        i.quantity(),
                        i.unit())
        ).toList());
        r.setSteps(List.copyOf(entry.steps()));
        Instant now = Instant.now();
        String photoRef = RecipeCatalog.photoRefFor(entry.slug());
        r.setPhotoRefs(List.of(new Recipe.PhotoRef(photoRef, now)));
        r.setMainPhotoRef(photoRef);
        r.setCreatedAt(now);
        r.setUpdatedAt(now);
        return r;
    }
}
