package be.kitchensync.recipe.service;

import be.kitchensync.recipe.domain.Recipe;
import be.kitchensync.recipe.domain.RecipeCategory;
import be.kitchensync.recipe.repository.RecipeRepository;
import be.kitchensync.recipe.web.ApiException;
import be.kitchensync.recipe.web.dto.CreateRecipeRequest;
import be.kitchensync.recipe.web.dto.PageResponse;
import be.kitchensync.recipe.web.dto.RecipeDto;
import be.kitchensync.recipe.web.dto.UpdateRecipePhotosRequest;
import be.kitchensync.recipe.web.dto.UpdateRecipeRequest;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;
import org.springframework.data.mongodb.core.MongoTemplate;
import org.springframework.data.mongodb.core.query.Criteria;
import org.springframework.data.mongodb.core.query.Query;
import org.springframework.stereotype.Service;

import java.time.Instant;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.regex.Pattern;

/**
 * Huishoudrecepten + globale receptencatalogus (API.md §4).
 *
 * <p>Tenancy: tenant-context komt <b>alleen</b> uit de gateway-headers
 * ({@code X-User-Id}/{@code X-Household-Id}) — nooit uit de body (AGENTS.md).
 * Buiten-jouw-huishouden = {@code 404} (anti-lek; uniform met "niet-bestaand").
 *
 * <p>Lezen: eigen huishoud-recepten ({@code /recipes}) + globale catalogus
 * ({@code /recipes/catalog}); globaal is voor iedereen leesbaar. Schrijven:
 * alleen huishoud-eigen recepten; globale zijn alleen-lezen
 * ({@code PATCH}/{@code DELETE}/{@code PUT photos} → {@code 404}).
 *
 * <p>Foto's: alleen <b>refs</b> naar de file-service (scope {@code recipes});
 * de galerij wijzigt uitsluitend via {@code updatePhotos} (PUT = volledige
 * vervanging). Verwijderen is <b>hard</b> (geen soft-delete-flag in het
 * contract; foto's blijven in de storage staan tot GC).
 */
@Service
public class RecipeService {

    private final RecipeRepository repository;
    private final MongoTemplate mongo;

    public RecipeService(RecipeRepository repository, MongoTemplate mongo) {
        this.repository = repository;
        this.mongo = mongo;
    }

    // ── Lezen ───────────────────────────────────────────────────────────

    /**
     * Globale receptencatalogus ({@code GET /recipes/catalog}, auth-only).
     * {@code category} = recept-categorie-slug (§4 note, v0.1.26);
     * onbekende slug → {@code 400 VALIDATION_ERROR}.
     */
    public PageResponse<RecipeDto> catalog(String search, String category,
                                           int page, int size) {
        Pageable pageable = PageRequest.of(page, size, Sort.by(Sort.Direction.ASC, "name"));
        Criteria c = Criteria.where("householdId").is(null);
        if (search != null && !search.trim().isEmpty()) {
            c.and("name").regex(Pattern.quote(search.trim()), "i");
        }
        String cat = validateCategoryFilter(category);
        if (cat != null) {
            c.and("category").is(cat);
        }
        return page(new Query(c).with(pageable), c, page, size);
    }

    /**
     * Huishoud-recepten ({@code GET /recipes}, lid). Zonder huishouden-header
     * = leeg resultaat (zelfde conventie als products
     * {@code scope=household} zonder huishouden: leeg, géén fout).
     *
     * @param category recept-categorie-slug (§4 note, v0.1.26);
     *                 onbekende slug → {@code 400 VALIDATION_ERROR}.
     * @param sort {@code name}/{@code createdAt}/{@code updatedAt},
     *             optioneel met {@code -} prefix voor dalend; default
     *             {@code createdAt} dalend.
     */
    public PageResponse<RecipeDto> list(String householdId, String search, String category,
                                        int page, int size, String sort) {
        Pageable pageable = PageRequest.of(page, size, parseSort(sort));
        String hh = householdId == null || householdId.isBlank() ? null : householdId.trim();
        Criteria c = Criteria.where("householdId").is(hh == null ? "" : hh);
        if (search != null && !search.trim().isEmpty()) {
            c.and("name").regex(Pattern.quote(search.trim()), "i");
        }
        String cat = validateCategoryFilter(category);
        if (cat != null) {
            c.and("category").is(cat);
        }
        return page(new Query(c).with(pageable), c, page, size);
    }

    /**
     * Één recept ({@code GET /recipes/{id}}, lid): globaal = voor iedereen
     * leesbaar, eigen huishouden = toegankelijk, andermans → 404.
     */
    public RecipeDto get(String id, String householdId) {
        Recipe r = repository.findById(id)
                .filter(x -> isAccessible(x, householdId))
                .orElseThrow(() -> notFound());
        return RecipeDto.from(r);
    }

    // ── Schrijven (alleen huishoud-eigen) ──────────────────────────────

    public RecipeDto create(String householdId, CreateRecipeRequest req) {
        requireHousehold(householdId);

        Recipe r = new Recipe();
        r.setId(UUID.randomUUID().toString());
        r.setHouseholdId(householdId);
        r.setName(req.name().trim());
        r.setDescription(blankToNull(req.description()));
        r.setCategory(normalizeCategory(req.category(), "category"));
        r.setPhotoRefs(List.of());
        r.setMainPhotoRef(null);
        r.setIngredients(mapIngredients(req.ingredients()));
        r.setSteps(normalizeSteps(req.steps()));
        r.setPortions(req.portions());
        r.setPrepMinutes(req.prepMinutes());
        r.setCookMinutes(req.cookMinutes());
        Instant now = Instant.now();
        r.setCreatedAt(now);
        r.setUpdatedAt(now);
        return RecipeDto.from(repository.save(r));
    }

    /**
     * Globaal recept kopiëren naar het huishouden
     * ({@code POST /recipes/{id}/fork}): nieuw id, {@code originRecipeId} =
     * bron, foto-refs overgenomen ( dezelfe file-refs — foto's zijn
     * ongewijzigde, alleen-lezen resources). Alleen <b>globale</b> recepten
     * zijn te forken; niet-globaal of niet-bestaand → 404 (anti-lek).
     */
    public RecipeDto fork(String id, String householdId) {
        requireHousehold(householdId);
        Recipe source = repository.findById(id)
                .filter(r -> r.getHouseholdId() == null)
                .orElseThrow(() -> notFound());

        Recipe copy = new Recipe();
        copy.setId(UUID.randomUUID().toString());
        copy.setHouseholdId(householdId);
        copy.setName(source.getName());
        copy.setDescription(source.getDescription());
        copy.setCategory(source.getCategory());
        copy.setPhotoRefs(source.getPhotoRefs() == null
                ? List.of()
                : source.getPhotoRefs().stream()
                        .map(p -> new Recipe.PhotoRef(p.getRef(), p.getCreatedAt()))
                        .toList());
        copy.setMainPhotoRef(source.getMainPhotoRef());
        copy.setIngredients(source.getIngredients() == null
                ? List.of()
                : source.getIngredients().stream()
                        .map(i -> new Recipe.Ingredient(i.getProductId(), i.getCustomName(),
                                i.getQuantity(), i.getUnit()))
                        .toList());
        copy.setSteps(source.getSteps() == null ? List.of() : List.copyOf(source.getSteps()));
        copy.setPortions(source.getPortions());
        copy.setPrepMinutes(source.getPrepMinutes());
        copy.setCookMinutes(source.getCookMinutes());
        copy.setOriginRecipeId(id);
        Instant now = Instant.now();
        copy.setCreatedAt(now);
        copy.setUpdatedAt(now);
        return RecipeDto.from(repository.save(copy));
    }

    public RecipeDto update(String id, String householdId, UpdateRecipeRequest req) {
        requireHousehold(householdId);
        Recipe r = repository.findById(id)
                .filter(x -> isOwn(x, householdId))
                .orElseThrow(() -> notFound()); // globaal of andermans → 404 (anti-lek)

        if (req.name() != null) {
            String name = req.name().trim();
            if (name.isEmpty()) {
                throw validationError("name", "Naam is verplicht.");
            }
            r.setName(name);
        }
        if (req.description() != null) {
            r.setDescription(blankToNull(req.description())); // "" = wissen
        }
        if (req.category() != null) {
            r.setCategory(normalizeCategory(req.category(), "category")); // "" = wissen
        }
        if (req.ingredients() != null) {
            r.setIngredients(mapIngredients(req.ingredients())); // leeg = wissen
        }
        if (req.steps() != null) {
            r.setSteps(normalizeSteps(req.steps())); // leeg = wissen
        }
        if (req.portions() != null) {
            if (req.portions() < 1) {
                throw validationError("portions", "Minimaal 1 portie.");
            }
            r.setPortions(req.portions());
        }
        if (req.prepMinutes() != null) {
            r.setPrepMinutes(normalizeMinutes(req.prepMinutes(), "prepMinutes"));
        }
        if (req.cookMinutes() != null) {
            r.setCookMinutes(normalizeMinutes(req.cookMinutes(), "cookMinutes"));
        }
        r.setUpdatedAt(Instant.now());
        return RecipeDto.from(repository.save(r));
    }

    /**
     * Galerij bijwerken ({@code PUT /recipes/{id}/photos}): volledige
     * vervanging; hoofd-foto moet in de lijst staan. Alleen eigen recepten.
     */
    public RecipeDto updatePhotos(String id, String householdId,
                                  UpdateRecipePhotosRequest req) {
        requireHousehold(householdId);
        Recipe r = repository.findById(id)
                .filter(x -> isOwn(x, householdId))
                .orElseThrow(() -> notFound());

        if (req.photoRefs() == null) {
            throw validationError("photoRefs",
                    "photoRefs is verplicht (PUT = volledige vervanging van de galerij).");
        }
        List<String> refs = req.photoRefs().stream()
                .filter(s -> s != null && !s.isBlank())
                .map(String::trim)
                .distinct()
                .toList();
        String main = blankToNull(req.mainPhotoRef());
        if (main != null && !refs.contains(main)) {
            throw validationError("mainPhotoRef", "De hoofd-foto moet één van de photoRefs zijn.");
        }
        Instant now = Instant.now();
        r.setPhotoRefs(refs.stream().map(ref -> new Recipe.PhotoRef(ref, now)).toList());
        r.setMainPhotoRef(main);
        r.setUpdatedAt(now);
        return RecipeDto.from(repository.save(r));
    }

    /**
     * Verwijderen ({@code DELETE /recipes/{id}}): <b>hard</b> — het contract
     * kent géén soft-delete-flag voor recepten; foto's blijven in de
     * file-storage staan tot GC. Alleen eigen recepten.
     */
    public void delete(String id, String householdId) {
        requireHousehold(householdId);
        Recipe r = repository.findById(id)
                .filter(x -> isOwn(x, householdId))
                .orElseThrow(() -> notFound());
        repository.delete(r);
    }

    // ── Helpers ─────────────────────────────────────────────────────────

    private PageResponse<RecipeDto> page(Query query, Criteria criteria, int page, int size) {
        List<Recipe> docs = mongo.find(query, Recipe.class);
        long total = mongo.count(new Query(criteria), Recipe.class);
        int totalPages = size > 0 ? (int) Math.ceil((double) total / size) : 0;
        List<RecipeDto> content = docs.stream().map(RecipeDto::from).toList();
        return PageResponse.of(content, total, totalPages, page, size);
    }

    private static Sort parseSort(String sort) {
        if (sort == null || sort.isBlank()) {
            return Sort.by(Sort.Direction.DESC, "createdAt");
        }
        List<Sort.Order> orders = new ArrayList<>();
        for (String part : sort.split(",")) {
            String p = part.trim();
            if (p.isEmpty()) {
                continue;
            }
            boolean desc = p.startsWith("-");
            String field = (desc ? p.substring(1) : p).trim();
            if (!field.equals("name") && !field.equals("createdAt") && !field.equals("updatedAt")) {
                throw validationError("sort",
                        "Onbekend sortveld: " + field + " (toegestaan: name, createdAt, updatedAt).");
            }
            orders.add(new Sort.Order(desc ? Sort.Direction.DESC : Sort.Direction.ASC, field));
        }
        if (orders.isEmpty()) {
            return Sort.by(Sort.Direction.DESC, "createdAt");
        }
        return Sort.by(orders);
    }

    private static boolean isAccessible(Recipe r, String householdId) {
        if (r.getHouseholdId() == null) {
            return true; // globaal = voor iedereen leesbaar
        }
        return householdId != null && r.getHouseholdId().equals(householdId);
    }

    private static boolean isOwn(Recipe r, String householdId) {
        return r.getHouseholdId() != null && r.getHouseholdId().equals(householdId);
    }

    private static void requireHousehold(String householdId) {
        if (householdId == null || householdId.isBlank()) {
            throw new ApiException(401, "UNAUTHENTICATED",
                    "Geen geldige sessie. Log opnieuw in.");
        }
    }

    private static List<Recipe.Ingredient> mapIngredients(
            List<CreateRecipeRequest.IngredientRequest> in) {
        if (in == null) {
            return List.of();
        }
        List<Recipe.Ingredient> out = new ArrayList<>(in.size());
        for (CreateRecipeRequest.IngredientRequest req : in) {
            String productId = blankToNull(req.productId());
            String customName = blankToNull(req.customName());
            if (productId == null && customName == null) {
                throw validationError("ingredients",
                        "Elke ingrediënt heeft een product of een naam nodig.");
            }
            Recipe.Ingredient ing = new Recipe.Ingredient();
            ing.setProductId(productId);
            ing.setCustomName(customName);
            ing.setQuantity(req.quantity());
            ing.setUnit(req.unit().trim());
            out.add(ing);
        }
        return out;
    }

    private static List<String> normalizeSteps(List<String> in) {
        if (in == null) {
            return List.of();
        }
        return in.stream()
                .filter(s -> s != null && !s.isBlank())
                .map(String::trim)
                .toList();
    }

    private static Integer normalizeMinutes(Integer minutes, String field) {
        if (minutes == null) {
            return null;
        }
        if (minutes == 0) {
            return null; // 0 = wissen (tri-state)
        }
        if (minutes < 0) {
            throw validationError(field, "Minuten mogen niet negatief zijn.");
        }
        return minutes;
    }

    private static ApiException validationError(String field, String message) {
        Map<String, Object> details = new LinkedHashMap<>();
        details.put(field, List.of(message));
        return new ApiException(400, "VALIDATION_ERROR",
                "De invoer is onvolledig of ongeldig.", details);
    }

    private static String blankToNull(String s) {
        if (s == null) {
            return null;
        }
        String t = s.trim();
        return t.isEmpty() ? null : t;
    }

    /**
     * Categorie-slugs normaliseren (API.md §4, v0.1.26): {@code null}/leeg
     * = niet gecategoriseerd; anders moet de slug geldig zijn
     * (case-insensitief), anders {@code 400 VALIDATION_ERROR}.
     */
    private static String normalizeCategory(String category, String field) {
        if (category == null || category.isBlank()) {
            return null;
        }
        if (!RecipeCategory.isValid(category)) {
            throw validationError(field,
                    "Onbekende recept-categorie: kies een van "
                            + RecipeCategory.IDS
                            + " (of laat het veld leeg).");
        }
        return RecipeCategory.normalize(category);
    }

    /**
     * Categorie-filter voor {@code GET /recipes} en
     * {@code GET /recipes/catalog}: afwezig/leeg = géén filter;
     * aangegeven moet de slug geldig zijn (case-insensitief),
     * anders {@code 400 VALIDATION_ERROR} (zelfde conventie als het
     * schrijven van een recept-categorie).
     */
    private static String validateCategoryFilter(String category) {
        if (category == null || category.isBlank()) {
            return null;
        }
        if (!RecipeCategory.isValid(category)) {
            throw validationError("category",
                    "Onbekende recept-categorie: kies een van "
                            + RecipeCategory.IDS + ".");
        }
        return RecipeCategory.normalize(category);
    }

    private static ApiException notFound() {
        return new ApiException(404, "RESOURCE_NOT_FOUND", "Er is geen recept met deze identifier.");
    }
}
