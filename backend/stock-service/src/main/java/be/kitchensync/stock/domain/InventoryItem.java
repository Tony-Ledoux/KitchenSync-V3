package be.kitchensync.stock.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Index;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

import java.time.Instant;
import java.time.LocalDate;

/**
 * Voorraaditem per huishouden (API.md §6: {@code InventoryItem}).
 *
 * <p>Twee exclusieve manieren om te benoemen: een catalogus-/huishoudproduct
 * ({@code productId}, woont bij recipe-service) óf een eigen vrij item
 * ({@code customName}).
 *
 * <p>Structuurde hoeveelheid (v0.1.32): {@code quantity} (getal) +
 * {@code unit} (statisch per item — de basis-eenheid van het product of de
 * eenheid van het eigen item; vóór: vrije tekst {@code quantityText} +
 * optionele {@code customUnit}; dev-database gewist, géén migratie).
 *
 * <p>{@code locationId = null} betekent: het item ligt nog in de
 * <b>Inname</b> (staging) — bv. net uit de winkel gehaald, nog niet weggezet.
 * Sorteren = {@code PATCH} met een {@code locationId} (API.md §6, v0.1.18).
 */
@Entity
@Table(name = "inventory_items", indexes = {
        @Index(name = "idx_inv_household", columnList = "household_id"),
        @Index(name = "idx_inv_location", columnList = "location_id")
})
public class InventoryItem {

    @Id
    @Column(length = 36)
    private String id;

    @Column(name = "household_id", nullable = false, length = 36)
    private String householdId;

    /** Null = Inname (staging): nog geen opslaglocatie toegewezen. */
    @Column(name = "location_id", length = 36)
    private String locationId;

    @Column(name = "product_id", length = 36)
    private String productId;

    @Column(name = "custom_name", length = 200)
    private String customName;

    /** Statische eenheid per item (v0.1.32); vóór: alleen {@code customUnit}. */
    @Column(name = "unit", nullable = false, length = 50)
    private String unit;

    @Column(name = "quantity", nullable = false)
    private double quantity;

    @Column(name = "expires_at")
    private LocalDate expiresAt;

    @Enumerated(EnumType.STRING)
    @Column(name = "source_type", length = 20)
    private ItemSourceType sourceType;

    @Column(name = "source_meal_id", length = 36)
    private String sourceMealId;

    @Column(name = "source_recipe_id", length = 36)
    private String sourceRecipeId;

    @Column(nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    @Column(nullable = false)
    private Instant updatedAt = Instant.now();

    /**
     * Ontdooide-status (v0.1.23): {@code true} zodra het item uit een
     * {@code DIEPVRIEZER}-locatie gehaald is (automatisch door de service);
     * de user kan het weer op {@code false} forceren (override).
     * Herinvriezen van een {@code thawed}-item vereist expliciete
     * bevestiging ({@code confirmRefreeze}, anders 409 — API.md §6).
     */
    @Column(nullable = false)
    private boolean thawed = false;

    /**
     * Datum waarop het product geopend is (v0.1.23); {@code null} = nog
     * niet als geopend gemarkeerd. Eenrichting: geopend is geopend.
     */
    @Column(name = "opened_at")
    private LocalDate openedAt;

    /**
     * Sinds wanneer het item in zijn huidige opslaglocatie (of de Inname)
     * ligt (v0.1.23) — automatisch bijgewerkt door de service bij elke
     * locatie-wissel. Basis voor de "hoe lang in opslag"-weergave en de
     * 2-uur-hint voor bederfelijke items in de Inname.
     */
    @Column(name = "placed_at", nullable = false)
    private Instant placedAt = Instant.now();

    protected InventoryItem() {
    }

    public InventoryItem(String id, String householdId, String locationId) {
        this.id = id;
        this.householdId = householdId;
        this.locationId = locationId;
    }

    public String getId() {
        return id;
    }

    public String getHouseholdId() {
        return householdId;
    }

    public String getLocationId() {
        return locationId;
    }

    public void setLocationId(String locationId) {
        this.locationId = (locationId == null || locationId.isBlank()) ? null : locationId;
        this.updatedAt = Instant.now();
    }

    public String getProductId() {
        return productId;
    }

    public void setProductId(String productId) {
        this.productId = (productId == null || productId.isBlank()) ? null : productId;
        this.updatedAt = Instant.now();
    }

    public String getCustomName() {
        return customName;
    }

    public void setCustomName(String customName) {
        this.customName = (customName == null || customName.isBlank()) ? null : customName;
        this.updatedAt = Instant.now();
    }

    public String getUnit() {
        return unit;
    }

    public void setUnit(String unit) {
        this.unit = (unit == null || unit.isBlank()) ? null : unit.trim();
        this.updatedAt = Instant.now();
    }

    public double getQuantity() {
        return quantity;
    }

    public void setQuantity(double quantity) {
        this.quantity = quantity;
        this.updatedAt = Instant.now();
    }

    public LocalDate getExpiresAt() {
        return expiresAt;
    }

    public void setExpiresAt(LocalDate expiresAt) {
        this.expiresAt = expiresAt;
        this.updatedAt = Instant.now();
    }

    public ItemSourceType getSourceType() {
        return sourceType;
    }

    public String getSourceMealId() {
        return sourceMealId;
    }

    public String getSourceRecipeId() {
        return sourceRecipeId;
    }

    public void setSource(ItemSourceType sourceType, String mealId, String recipeId) {
        this.sourceType = sourceType;
        this.sourceMealId = (mealId == null || mealId.isBlank()) ? null : mealId;
        this.sourceRecipeId = (recipeId == null || recipeId.isBlank()) ? null : recipeId;
        this.updatedAt = Instant.now();
    }

    public Instant getCreatedAt() {
        return createdAt;
    }

    public Instant getUpdatedAt() {
        return updatedAt;
    }

    public boolean isThawed() {
        return thawed;
    }

    public void setThawed(boolean thawed) {
        this.thawed = thawed;
        this.updatedAt = Instant.now();
    }

    public LocalDate getOpenedAt() {
        return openedAt;
    }

    public void setOpenedAt(LocalDate openedAt) {
        this.openedAt = openedAt;
        this.updatedAt = Instant.now();
    }

    public Instant getPlacedAt() {
        return placedAt;
    }

    /**
     * @param placedAt {@code null} = ongewijzigd.
     */
    public void setPlacedAt(Instant placedAt) {
        if (placedAt != null) {
            this.placedAt = placedAt;
        }
    }
}
