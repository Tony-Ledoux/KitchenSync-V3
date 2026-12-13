package be.kitchensync.recipe.service;

import be.kitchensync.recipe.domain.Product;
import be.kitchensync.recipe.repository.CategoryRepository;
import be.kitchensync.recipe.repository.ProductRepository;
import be.kitchensync.recipe.web.ApiException;
import be.kitchensync.recipe.web.dto.CreateProductRequest;
import be.kitchensync.recipe.web.dto.PageResponse;
import be.kitchensync.recipe.web.dto.ProductDto;
import be.kitchensync.recipe.web.dto.UpdateProductRequest;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;
import org.springframework.data.mongodb.core.MongoTemplate;
import org.springframework.data.mongodb.core.query.Criteria;
import org.springframework.data.mongodb.core.query.Query;
import org.springframework.stereotype.Service;

import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

/**
 * Productcatalogus (API.md §4).
 *
 * <p>Tenancy: tenant-context komt <b>alleen</b> uit de gateway-headers
 * ({@code X-User-Id}/{@code X-Household-Id}) — nooit uit de body (AGENTS.md).
 * Buiten-jouw-huishouden = {@code 404} (anti-lek; uniform met "niet-bestaand").
 *
 * <p>Lezen: globale producten + eigen huishoud-producten (actief, niet
 * soft-gedelete). Schrijven: alleen huishoud-eigen producten; globale zijn
 * alleen-lezen ({@code PATCH}/{@code DELETE} → {@code 404}).
 */
@Service
public class ProductService {

    private final ProductRepository repository;
    private final CategoryRepository categoryRepository;
    private final MongoTemplate mongo;

    public ProductService(ProductRepository repository, CategoryRepository categoryRepository,
                          MongoTemplate mongo) {
        this.repository = repository;
        this.categoryRepository = categoryRepository;
        this.mongo = mongo;
    }

    // ── Lezen ───────────────────────────────────────────────────────────

    public PageResponse<ProductDto> list(String householdId, String category, String search,
                                         String scope, int page, int size) {
        String s = scope == null ? null : scope.trim().toLowerCase();
        if (s != null && !s.isEmpty() && !s.equals("global") && !s.equals("household")) {
            Map<String, Object> details = new LinkedHashMap<>();
            details.put("scope", List.of("Onbekende scope: gebruik 'global' of 'household'."));
            throw new ApiException(400, "VALIDATION_ERROR",
                    "De invoer is onvolledig of ongeldig.", details);
        }
        Pageable pageable = PageRequest.of(page, size, Sort.by(Sort.Direction.ASC, "name"));
        Criteria criteria = baseCriteria(category, search);
        // Eén `householdId`-conditie per query — twee condities op dezelfde
        // key (via `.and`) zijn een ongeldige Mongo-query. `baseCriteria`
        // draagt de search/category-filters, hier de tenant-conditie.
        String hh = householdId == null || householdId.isBlank() ? null : householdId.trim();
        if ("global".equals(s)) {
            criteria.and("householdId").is(null);
        } else if ("household".equals(s)) {
            // Zonder huishouden = geen eigen producten
            // (never-match → leeg resultaat, géén fout).
            criteria.and("householdId").is(hh == null ? "" : hh);
        } else if (hh != null) {
            // Zonder scope: globaal + eigen huishouden; andermans blijft uit.
            criteria.and("householdId").in(java.util.Arrays.asList(null, hh));
        } else {
            criteria.and("householdId").is(null);
        }
        Query query = new Query(criteria).with(pageable);
        List<Product> docs = mongo.find(query, Product.class);
        long total = mongo.count(new Query(criteria), Product.class);
        int totalPages = size > 0 ? (int) Math.ceil((double) total / size) : 0;
        List<ProductDto> content = docs.stream().map(ProductDto::from).toList();
        return PageResponse.of(content, total, totalPages, page, size);
    }

    public ProductDto get(String id, String householdId) {
        Product p = repository.findById(id)
                .filter(x -> isAccessible(x, householdId))
                .orElseThrow(() -> notFound());
        return ProductDto.from(p);
    }

    // ── Schrijven (alleen huishoud-eigen) ──────────────────────────────

    public ProductDto create(String householdId, CreateProductRequest req) {
        requireHousehold(householdId);
        String category = normalize(req.category());
        validateCategory(category);

        Product p = new Product();
        p.setId(UUID.randomUUID().toString());
        p.setHouseholdId(householdId);
        p.setName(normalize(req.name()));
        p.setCategory(category);
        p.setUnit(normalize(req.unit()));
        p.setUnits(mapUnits(req.units()));
        p.setAllergens(normalizeAllergens(req.allergens()));
        p.setPhotoRef(blankToNull(req.photoRef()));
        p.setStorageRules(mapStorage(req.storage()));
        Instant now = Instant.now();
        p.setCreatedAt(now);
        p.setUpdatedAt(now);
        return ProductDto.from(repository.save(p));
    }

    public ProductDto update(String id, String householdId, UpdateProductRequest req) {
        requireHousehold(householdId);
        Product p = repository.findById(id)
                .filter(x -> isOwn(x, householdId))
                .orElseThrow(() -> notFound()); // globaal of andermans → 404 (anti-lek)

        if (req.name() != null) {
            p.setName(normalize(req.name()));
        }
        if (req.category() != null) {
            String category = normalize(req.category());
            validateCategory(category);
            p.setCategory(category);
        }
        if (req.unit() != null) {
            p.setUnit(normalize(req.unit()));
        }
        if (req.units() != null) {
            p.setUnits(mapUnits(req.units()));
        }
        if (req.allergens() != null) {
            p.setAllergens(normalizeAllergens(req.allergens()));
        }
        if (req.photoRef() != null) {
            p.setPhotoRef(blankToNull(req.photoRef()));
        }
        if (req.storage() != null) {
            p.setStorageRules(mapStorage(req.storage()));
        }
        p.setUpdatedAt(Instant.now());
        return ProductDto.from(repository.save(p));
    }

    public void delete(String id, String householdId) {
        requireHousehold(householdId);
        Product p = repository.findById(id)
                .filter(x -> isOwn(x, householdId))
                .orElseThrow(() -> notFound()); // globaal of andermans → 404 (anti-lek)
        p.setDeletedAt(Instant.now()); // soft-delete
        p.setUpdatedAt(Instant.now());
        repository.save(p);
    }

    // ── Helpers ─────────────────────────────────────────────────────────

    private static Criteria baseCriteria(String category, String search) {
        // Canoniek: Criteria.where(...) als eerste, daarna .and(...)-ketting.
        // {deletedAt: null} matcht zowel expliciet-null als ontbrekend veld.
        // NB: géén `householdId`-conditie hier — die staat exact één keer in
        // [list] (twee condities op dezelfde key = ongeldige Mongo-query).
        Criteria c = Criteria.where("deletedAt").is(null);
        if (category != null && !category.isBlank()) {
            c.and("category").is(category.trim());
        }
        if (search != null && !search.trim().isEmpty()) {
            c.and("name").regex(java.util.regex.Pattern.quote(search.trim()), "i");
        }
        return c;
    }

    private static boolean isAccessible(Product p, String householdId) {
        if (p.getHouseholdId() == null) {
            return true; // globaal = voor iedereen leesbaar
        }
        return householdId != null && p.getHouseholdId().equals(householdId);
    }

    private static boolean isOwn(Product p, String householdId) {
        return p.getHouseholdId() != null && p.getHouseholdId().equals(householdId);
    }

    private static void requireHousehold(String householdId) {
        if (householdId == null || householdId.isBlank()) {
            throw new ApiException(401, "UNAUTHENTICATED",
                    "Geen geldige sessie. Log opnieuw in.");
        }
    }

    private void validateCategory(String category) {
        if (!categoryRepository.existsById(category)) {
            Map<String, Object> details = new LinkedHashMap<>();
            details.put("category", List.of("Onbekende categorie."));
            throw new ApiException(400, "VALIDATION_ERROR",
                    "De invoer is onvolledig of ongeldig.", details);
        }
    }

    private static List<Product.UnitOption> mapUnits(List<CreateProductRequest.UnitRequest> in) {
        if (in == null) {
            return null;
        }
        return in.stream().map(u -> {
            Product.UnitOption opt = new Product.UnitOption();
            opt.setName(u.name());
            opt.setBaseAmount(u.baseAmount());
            opt.setBaseUnit(u.baseUnit());
            return opt;
        }).toList();
    }

    private static List<String> normalizeAllergens(List<String> in) {
        if (in == null) {
            return List.of();
        }
        return in.stream()
                .filter(s -> s != null && !s.isBlank())
                .map(String::trim)
                .distinct()
                .toList();
    }

    private static Product.StorageRules mapStorage(CreateProductRequest.StorageRequest in) {
        if (in == null) {
            return null;
        }
        return new Product.StorageRules(
                in.preferred(),
                in.closed() == null ? null : new LinkedHashMap<>(in.closed()),
                in.open() == null ? null : new LinkedHashMap<>(in.open()));
    }

    private static String normalize(String s) {
        if (s == null) {
            throw new ApiException(400, "VALIDATION_ERROR", "De invoer is onvolledig of ongeldig.");
        }
        String t = s.trim();
        if (t.isEmpty()) {
            throw new ApiException(400, "VALIDATION_ERROR", "De invoer is onvolledig of ongeldig.");
        }
        return t;
    }

    private static String blankToNull(String s) {
        if (s == null) {
            return null;
        }
        String t = s.trim();
        return t.isEmpty() ? null : t;
    }

    private static ApiException notFound() {
        return new ApiException(404, "RESOURCE_NOT_FOUND", "Er is geen product met deze identifier.");
    }
}
