package be.kitchensync.planning.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Index;
import jakarta.persistence.Table;
import jakarta.persistence.UniqueConstraint;

import java.time.Instant;
import java.time.LocalDate;

/**
 * Geplande maaltijd (API.md §5, v0.1.33).
 *
 * <p>Eén (huishouden, dag, type) = één rij: maximum één hoofdgerecht
 * én één dessert per dag. {@code recipeSnapshotName} = de receptnaam op
 * het moment van plannen, zodat een receptnaamswijziging bij recipe-service
 * het weekplan niet achteraf verandert.
 */
@Entity
@Table(name = "meals", uniqueConstraints = {
        @UniqueConstraint(name = "uk_meals_household_date_type",
                columnNames = {"household_id", "date", "type"})
}, indexes = {
        @Index(name = "idx_meals_household_date", columnList = "household_id, date")
})
public class Meal {

    @Id
    @Column(length = 36)
    private String id;

    @Column(name = "household_id", nullable = false, length = 36)
    private String householdId;

    @Column(name = "date", nullable = false)
    private LocalDate date;

    @Column(name = "recipe_id", nullable = false, length = 36)
    private String recipeId;

    @Column(name = "recipe_snapshot_name", nullable = false, length = 300)
    private String recipeSnapshotName;

    @Enumerated(EnumType.STRING)
    @Column(name = "type", nullable = false, length = 10)
    private MealType type;

    @Column(nullable = false, updatable = false)
    private Instant createdAt;

    @Column(nullable = false)
    private Instant updatedAt;

    protected Meal() {
    }

    public Meal(String id, String householdId, LocalDate date,
                String recipeId, String recipeSnapshotName, MealType type) {
        this.id = id;
        this.householdId = householdId;
        this.date = date;
        this.recipeId = recipeId;
        this.recipeSnapshotName = recipeSnapshotName;
        this.type = type;
        this.createdAt = Instant.now();
        this.updatedAt = this.createdAt;
    }

    public String getId() {
        return id;
    }

    public String getHouseholdId() {
        return householdId;
    }

    public LocalDate getDate() {
        return date;
    }

    public void setDate(LocalDate date) {
        this.date = date;
        this.updatedAt = Instant.now();
    }

    public String getRecipeId() {
        return recipeId;
    }

    public void setRecipeId(String recipeId) {
        this.recipeId = recipeId;
        this.updatedAt = Instant.now();
    }

    public String getRecipeSnapshotName() {
        return recipeSnapshotName;
    }

    public void setRecipeSnapshotName(String recipeSnapshotName) {
        this.recipeSnapshotName = recipeSnapshotName;
        this.updatedAt = Instant.now();
    }

    public MealType getType() {
        return type;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }

    public Instant getUpdatedAt() {
        return updatedAt;
    }
}
