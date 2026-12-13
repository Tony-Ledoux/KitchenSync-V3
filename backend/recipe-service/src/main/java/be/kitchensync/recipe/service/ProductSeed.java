package be.kitchensync.recipe.service;

import be.kitchensync.recipe.domain.Category;
import be.kitchensync.recipe.domain.LocationType;
import be.kitchensync.recipe.domain.Product;
import be.kitchensync.recipe.repository.CategoryRepository;
import be.kitchensync.recipe.repository.ProductRepository;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.stereotype.Component;

import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

/**
 * Seedt de productcatalogus bij opstarten (API.md §4: "ge-seed: 30 producten /
 * 10 categorieën"). Idempotent (zelfde conventie als {@link AllergenSeed}):
 * alleen ontbrekende documenten worden aangemaakt; bestaande (eventueel
 * aangepaste) blijven onaangetast.
 *
 * <p>Volgorde: eerst de categorieën (producten refereren naar de
 * categorie-UUID), daarna de producten. Globale producten krijgen een
 * deterministische name-based UUID (v3) zodat referenties over omgevingen
 * stabiel blijven (zelfde rationale als de allergen-slugs).
 */
@Component
public class ProductSeed implements ApplicationRunner {

    private static final Logger log = LoggerFactory.getLogger(ProductSeed.class);

    private final CategoryRepository categoryRepository;
    private final ProductRepository productRepository;

    public ProductSeed(CategoryRepository categoryRepository, ProductRepository productRepository) {
        this.categoryRepository = categoryRepository;
        this.productRepository = productRepository;
    }

    @Override
    public void run(ApplicationArguments args) {
        seedCategories();
        int created = seedProducts();
        log.info("Productcatalogus: {} product(en) aangemaakt (totaal {})",
                created, ProductCatalog.PRODUCTS.size());
    }

    private void seedCategories() {
        int created = 0;
        for (ProductCatalog.CategoryEntry entry : ProductCatalog.CATEGORIES) {
            UUID id = ProductCatalog.categoryIdFor(entry.slug());
            if (categoryRepository.findById(id.toString()).isEmpty()) {
                categoryRepository.save(new Category(id.toString(), entry.name(), entry.order()));
                created++;
            }
        }
        if (created > 0) {
            log.info("Productcategorieën: {} categorieën aangemaakt (totaal {})",
                    created, ProductCatalog.CATEGORIES.size());
        }
    }

    private int seedProducts() {
        int created = 0;
        for (ProductCatalog.ProductEntry entry : ProductCatalog.PRODUCTS) {
            UUID id = ProductCatalog.idFor(entry.slug());
            if (productRepository.findById(id.toString()).isPresent()) {
                continue;
            }
            Product product = toDomain(entry);
            product.setId(id.toString());
            productRepository.save(product);
            created++;
        }
        return created;
    }

    private Product toDomain(ProductCatalog.ProductEntry entry) {
        Product p = new Product();
        p.setHouseholdId(null); // globaal
        p.setName(entry.name());
        p.setCategory(ProductCatalog.categoryIdFor(entry.categorySlug()).toString());
        p.setUnit(entry.unit());
        p.setUnits(entry.units().stream().map(u -> {
            Product.UnitOption opt = new Product.UnitOption();
            opt.setName(u.name());
            opt.setBaseAmount(u.baseAmount());
            opt.setBaseUnit(u.baseUnit());
            return opt;
        }).toList());
        p.setAllergens(List.copyOf(entry.allergens()));
        p.setPhotoRef("files/public/catalog/" + entry.slug() + ".png");
        p.setStorageRules(new Product.StorageRules(entry.preferred(),
                entry.closed() == null ? null : new LinkedHashMap<>(entry.closed()),
                entry.open() == null || entry.open().isEmpty() ? null : new LinkedHashMap<>(entry.open())));
        Instant now = Instant.now();
        p.setCreatedAt(now);
        p.setUpdatedAt(now);
        return p;
    }
}
