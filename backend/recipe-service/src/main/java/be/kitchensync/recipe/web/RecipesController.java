package be.kitchensync.recipe.web;

import be.kitchensync.recipe.service.RecipeRatingService;
import be.kitchensync.recipe.service.RecipeService;
import be.kitchensync.recipe.web.dto.CreateRecipeRequest;
import be.kitchensync.recipe.web.dto.PageResponse;
import be.kitchensync.recipe.web.dto.RateRecipeRequest;
import be.kitchensync.recipe.web.dto.RatingAverageDto;
import be.kitchensync.recipe.web.dto.RecipeDto;
import be.kitchensync.recipe.web.dto.RecipeRatingDto;
import be.kitchensync.recipe.web.dto.UpdateRecipePhotosRequest;
import be.kitchensync.recipe.web.dto.UpdateRecipeRequest;
import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

/**
 * Recepten (API.md §4): huishoud-recepten (CRUD) + globale receptencatalogus
 * + foto-galerij (refs naar file-service, scope {@code recipes}).
 *
 * <p>Tenant-context komt <b>alleen</b> uit de gateway-headers
 * ({@code X-User-Id}/{@code X-Household-Id}), nooit uit de body (AGENTS.md).
 * Schrijf-endpoints zijn <b>lid-only</b>: zonder {@code X-Household-Id}
 * → {@code 401 UNAUTHENTICATED}. Globale recepten zijn alleen-lezen:
 * {@code PATCH}/{@code DELETE}/{@code PUT photos} → {@code 404} (anti-lek).
 *
 * <p>Ratings (v0.1.31): huishoudensvoorkeur per recept —
 * {@code POST /recipes/{id}/ratings} (upsert per profiel, óók "namens
 * kind"), {@code GET .../ratings} en {@code GET .../ratings/average}.
 */
@RestController
@RequestMapping("/recipes")
public class RecipesController {

    private final RecipeService service;
    private final RecipeRatingService ratingService;

    public RecipesController(RecipeService service, RecipeRatingService ratingService) {
        this.service = service;
        this.ratingService = ratingService;
    }

    /**
     * Globale receptencatalogus (auth):
     * {@code ?search=&category=&page=&size=}.
     * {@code category} = recept-categorie-slug (§4 note); onbekende slug →
     * {@code 400 VALIDATION_ERROR}.
     * Letterlijke path-secant wint van {@code /{id}} — géén conflict.
     */
    @GetMapping("/catalog")
    public PageResponse<RecipeDto> catalog(
            @RequestHeader("X-User-Id") String userId,
            @RequestParam(required = false) String search,
            @RequestParam(required = false) String category,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return service.catalog(search, category, page, size);
    }

    /**
     * Huishoud-recepten (lid):
     * {@code ?search=&category=&page=&size=&sort=createdAt,name}.
     * {@code category} = recept-categorie-slug (§4 note); onbekende slug →
     * {@code 400 VALIDATION_ERROR}.
     * Zonder huishouden-header = leeg resultaat (conventie §4,
     * {@code scope=household}).
     */
    @GetMapping
    public PageResponse<RecipeDto> list(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader(value = "X-Household-Id", required = false) String householdId,
            @RequestParam(required = false) String search,
            @RequestParam(required = false) String category,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size,
            @RequestParam(required = false) String sort) {
        return service.list(householdId, search, category, page, size, sort);
    }

    /** Één recept (lid; globaal ook via catalog) inclusief ingredienten. */
    @GetMapping("/{id}")
    public RecipeDto get(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader(value = "X-Household-Id", required = false) String householdId,
            @PathVariable String id) {
        return service.get(id, householdId);
    }

    /** Nieuw huishoud-recept (lid). */
    @PostMapping
    public RecipeDto create(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @Valid @RequestBody CreateRecipeRequest req) {
        return service.create(householdId, req);
    }

    /**
     * Wijzigen (lid, <b>eigen</b> recept; globaal → 404). Tri-state:
     * {@code null} = ongewijzigd, {@code ""} = wissen (strings), leeg
     * lijst = wissen alle, {@code 0} = wissen (minuten).
     */
    @PatchMapping("/{id}")
    public RecipeDto update(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @PathVariable String id,
            @Valid @RequestBody UpdateRecipeRequest req) {
        return service.update(id, householdId, req);
    }

    /**
     * Verwijderen (lid, <b>eigen</b> recept; globaal → 404). Hard-delete;
     * foto's blijven in de file-storage staan tot GC.
     */
    @DeleteMapping("/{id}")
    public ResponseEntity<Void> delete(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @PathVariable String id) {
        service.delete(id, householdId);
        return ResponseEntity.noContent().build();
    }

    /**
     * Galerij bijwerken (lid, <b>eigen</b> recept; globaal → 404):
     * {@code {photoRefs, mainPhotoRef}} — PUT = volledige vervanging.
     * De foto's zelf worden eerst geupload via file-service
     * ({@code POST /files}, scope {@code recipes}).
     */
    @PutMapping("/{id}/photos")
    public RecipeDto updatePhotos(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @PathVariable String id,
            @Valid @RequestBody UpdateRecipePhotosRequest req) {
        return service.updatePhotos(id, householdId, req);
    }

    // ── Ratings (v0.1.31) ──────────────────────────────────────────────

    /**
     * Rating (lid) zetten of bijwerken — upsert per profiel
     * (huishouden + recept + profiel). {@code forProfileId} = id van een
     * kindprofiel van dit huishouden (ouders raten vóór de kinderen) of
     * leeg = vóór de aanroeper zelf.
     */
    @PostMapping("/{id}/ratings")
    public RecipeRatingDto rate(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @PathVariable String id,
            @Valid @RequestBody RateRecipeRequest req) {
        return ratingService.upsert(id, userId, householdId, req);
    }

    /** Alle ratings van dit recept in het huishouden (lid). */
    @GetMapping("/{id}/ratings")
    public List<RecipeRatingDto> ratings(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @PathVariable String id) {
        return ratingService.list(id, userId, householdId);
    }

    /** Gemiddelde + aantal ratings in het huishouden (lid). */
    @GetMapping("/{id}/ratings/average")
    public RatingAverageDto ratingAverage(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @PathVariable String id) {
        return ratingService.average(id, userId, householdId);
    }

    /**
     * Eigen rating wissen (lid): {@code ?profileId=kindId} voor de rating
     * namens dat kind; anders de eigen. Niet-bestaand → 404.
     */
    @DeleteMapping("/{id}/ratings")
    public ResponseEntity<Void> deleteRating(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @PathVariable String id,
            @RequestParam(required = false) String profileId) {
        ratingService.delete(id, userId, householdId, profileId);
        return ResponseEntity.noContent().build();
    }
}
