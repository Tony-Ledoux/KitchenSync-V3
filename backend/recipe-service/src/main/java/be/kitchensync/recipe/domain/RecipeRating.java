package be.kitchensync.recipe.domain;

import org.springframework.data.annotation.Id;
import org.springframework.data.mongodb.core.index.CompoundIndex;
import org.springframework.data.mongodb.core.mapping.Document;

import java.time.Instant;

/**
 * Huishoudensrating op een recept (API.md §4, v0.1.31).
 *
 * <p>Eén rating per <b>huishouden + recept + profiel</b>: het profiel is
 * óf een volwassene ({@code profileId} = user-id, zelf gerate) óf een
 * kindprofiel ({@code profileId} = child-id — ouders raten vóór de
 * kinderen, want die hebben géén account). Zodoende telt elk huishoudenlid
 * — incl. elk kind — exact één stem in het gemiddelde; een kind is een
 * keer gerate en dan is die stem gezet (upsert, nooit een tweede record).
 *
 * <p>{@code ratedByUserId} is de (gateway-geauthenticeerde) aanroeper die
 * de rating zette/wijzigde — audit-traag, ook bij "namens kind".
 *
 * <p>Tenancy: {@code householdId} komt uitsluitend uit de
 * gateway-header ({@code X-Household-Id}) — nooit uit de body (AGENTS.md).
 */
@Document(collection = "recipe_ratings")
@CompoundIndex(name = "uniq_household_recipe_profile", unique = true,
        def = "{'householdId': 1, 'recipeId': 1, 'profileId': 1}")
@CompoundIndex(name = "idx_recipe_household", def = "{'recipeId': 1, 'householdId': 1}")
public class RecipeRating {

    @Id
    private String id;

    private String householdId;

    private String recipeId;

    /** User-id (zelf) óf kindprofiel-id (namens kind). */
    private String profileId;

    /** De user die de rating feitelijk zette (X-User-Id). */
    private String ratedByUserId;

    /** 1..5 sterren. */
    private int value;

    private String comment;

    private Instant createdAt;

    private Instant updatedAt;

    public RecipeRating() {
        // voor Spring Data
    }

    public String getId() {
        return id;
    }

    public void setId(String id) {
        this.id = id;
    }

    public String getHouseholdId() {
        return householdId;
    }

    public void setHouseholdId(String householdId) {
        this.householdId = householdId;
    }

    public String getRecipeId() {
        return recipeId;
    }

    public void setRecipeId(String recipeId) {
        this.recipeId = recipeId;
    }

    public String getProfileId() {
        return profileId;
    }

    public void setProfileId(String profileId) {
        this.profileId = profileId;
    }

    public String getRatedByUserId() {
        return ratedByUserId;
    }

    public void setRatedByUserId(String ratedByUserId) {
        this.ratedByUserId = ratedByUserId;
    }

    public int getValue() {
        return value;
    }

    public void setValue(int value) {
        this.value = value;
    }

    public String getComment() {
        return comment;
    }

    public void setComment(String comment) {
        this.comment = comment;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }

    public void setCreatedAt(Instant createdAt) {
        this.createdAt = createdAt;
    }

    public Instant getUpdatedAt() {
        return updatedAt;
    }

    public void setUpdatedAt(Instant updatedAt) {
        this.updatedAt = updatedAt;
    }
}
