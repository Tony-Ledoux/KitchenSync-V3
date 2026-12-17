package be.kitchensync.recipe.service;

import be.kitchensync.recipe.domain.RecipeRating;
import be.kitchensync.recipe.repository.RecipeRatingRepository;
import be.kitchensync.recipe.repository.RecipeRepository;
import be.kitchensync.recipe.web.ApiException;
import be.kitchensync.recipe.web.dto.RateRecipeRequest;
import be.kitchensync.recipe.web.dto.RatingAverageDto;
import be.kitchensync.recipe.web.dto.RecipeRatingDto;
import org.springframework.stereotype.Service;

import java.time.Instant;
import java.util.List;
import java.util.UUID;

/**
 * Huishoudens-ratings op recepten (API.md §4, v0.1.31).
 *
 * <p>Eén rating per <b>huishouden + recept + profiel</b>: het profiel is
 * de aanroeper zelf óf een kindprofiel van dat huishouden (ouders raten
 * vóór de kinderen — die hebben géén account; geverifieerd via
 * auth-service). Herhaald raten voor hetzelfde profiel = <b>upsert</b>:
 * de stem wordt bijgeschreven, nooit een tweede record — dus een kind
 * telt exact één keer, ongeacht welke ouder de laatste zet.
 *
 * <p>Ratings bestaan op <b>elk</b> leesbaar recept (globaal én huishoud-eigen):
 * ze zijn de huishoudensvoorkeur die planning-service later consument
 * (samen met de maaltijd-ratings van de aanwezigheid).
 *
 * <p>Tenancy: {@code householdId} uit de gateway-header
 * ({@code X-Household-Id}) — nooit uit de body (AGENTS.md);
 * buiten-jouw-tenant = {@code 404}.
 */
@Service
public class RecipeRatingService {

    private final RecipeRepository recipes;
    private final RecipeRatingRepository ratings;
    private final HouseholdClient householdClient;

    public RecipeRatingService(RecipeRepository recipes,
                               RecipeRatingRepository ratings,
                               HouseholdClient householdClient) {
        this.recipes = recipes;
        this.ratings = ratings;
        this.householdClient = householdClient;
    }

    // ── Schrijven ───────────────────────────────────────────────────────

    /**
     * Rating zetten of bijwerken (upsert per profiel):
     * {@code forProfileId} = kindprofiel-id (valide kind uit dit
     * huishouden) óf {@code null}/leeg = de aanroeper zelf.
     */
    public RecipeRatingDto upsert(String recipeId, String userId, String householdId,
                                  RateRecipeRequest req) {
        requireHousehold(householdId);
        requireReadableRecipe(recipeId, householdId);

        String profileId = blankToNull(req.forProfileId());
        if (profileId == null) {
            profileId = userId; // rating vóór jezelf
        } else if (!profileId.equals(userId)) {
            // "Namens kind": kind moet in dit huishouden zitten (auth-service).
            if (!householdClient.isChildInHousehold(userId, householdId, profileId)) {
                throw notFound(); // onbekend/ander huishouden = 404 (anti-lek)
            }
        }

        Instant now = Instant.now();
        RecipeRating existing = ratings
                .findByHouseholdIdAndRecipeIdAndProfileId(householdId, recipeId, profileId)
                .orElse(null);
        if (existing == null) {
            existing = new RecipeRating();
            existing.setId(UUID.randomUUID().toString());
            existing.setHouseholdId(householdId);
            existing.setRecipeId(recipeId);
            existing.setProfileId(profileId);
            existing.setCreatedAt(now);
        }
        existing.setRatedByUserId(userId);
        existing.setValue(req.value());
        existing.setComment(blankToNull(req.comment()));
        existing.setUpdatedAt(now);
        return RecipeRatingDto.from(ratings.save(existing));
    }

    /**
     * Eigen rating wissen: {@code profileId} = kindprofiel (namens kind)
     * óf {@code null} = de eigen rating. Niet-bestaand → 404.
     */
    public void delete(String recipeId, String userId, String householdId, String profileId) {
        requireHousehold(householdId);
        requireReadableRecipe(recipeId, householdId);

        String target = blankToNull(profileId);
        if (target == null) {
            target = userId;
        } else if (!target.equals(userId)) {
            if (!householdClient.isChildInHousehold(userId, householdId, target)) {
                throw notFound();
            }
        }
        RecipeRating existing = ratings
                .findByHouseholdIdAndRecipeIdAndProfileId(householdId, recipeId, target)
                .orElseThrow(() -> notFound());
        ratings.delete(existing);
    }

    // ── Lezen ───────────────────────────────────────────────────────────

    /** Alle ratings van dit recept in het huishouden (per profiel). */
    public List<RecipeRatingDto> list(String recipeId, String userId, String householdId) {
        requireHousehold(householdId);
        requireReadableRecipe(recipeId, householdId);
        return ratings.findByHouseholdIdAndRecipeId(householdId, recipeId).stream()
                .map(RecipeRatingDto::from)
                .toList();
    }

    /**
     * Gemiddelde + aantal (afgerond op 1 decimaal) — de huishoudens-
     * voorkeur voor dit recept (vóór planning/suggesties).
     */
    public RatingAverageDto average(String recipeId, String userId, String householdId) {
        requireHousehold(householdId);
        requireReadableRecipe(recipeId, householdId);
        List<RecipeRating> all = ratings.findByHouseholdIdAndRecipeId(householdId, recipeId);
        if (all.isEmpty()) {
            return new RatingAverageDto(0, 0);
        }
        double sum = all.stream().mapToInt(RecipeRating::getValue).average().orElse(0);
        return new RatingAverageDto(Math.round(sum * 10) / 10.0, all.size());
    }

    // ── Helpers ─────────────────────────────────────────────────────────

    private void requireReadableRecipe(String recipeId, String householdId) {
        recipes.findById(recipeId)
                .filter(r -> r.getHouseholdId() == null
                        || r.getHouseholdId().equals(householdId))
                .orElseThrow(() -> notFound()); // andermans/niet-bestaand → 404 (anti-lek)
    }

    private static void requireHousehold(String householdId) {
        if (householdId == null || householdId.isBlank()) {
            throw new ApiException(401, "UNAUTHENTICATED",
                    "Geen geldige sessie. Log opnieuw in.");
        }
    }

    private static ApiException notFound() {
        return new ApiException(404, "RESOURCE_NOT_FOUND",
                "Het recept (of de rating) bestaat niet of is niet beschikbaar voor dit huishouden.");
    }

    private static String blankToNull(String s) {
        if (s == null) {
            return null;
        }
        String t = s.trim();
        return t.isEmpty() ? null : t;
    }
}
