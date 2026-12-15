package be.kitchensync.auth.domain;

import jakarta.persistence.CollectionTable;
import jakarta.persistence.Column;
import jakarta.persistence.ElementCollection;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.OrderColumn;
import jakarta.persistence.Table;

import java.time.Instant;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;

/**
 * Kindprofiel (API.md §2.3/§3): géén account, géén tokens — hoort bij het
 * huishouden en wordt door alle leden beheerd. Telt wél mee in aanwezigheid.
 */
@Entity
@Table(name = "child_profiles")
public class ChildProfile {

    @Id
    @Column(length = 36)
    private String id;

    @Column(name = "household_id", nullable = false, length = 36)
    private String householdId;

    @Column(nullable = false, length = 100)
    private String name;

    @Column
    private LocalDate birthDate;

    /** Ref naar het weekrooster in planning-service (PresenceSchedule). */
    @Column(name = "schedule_ref", length = 36)
    private String scheduleRef;

    @ElementCollection
    @CollectionTable(name = "child_allergens", joinColumns = @JoinColumn(name = "child_id"))
    @OrderColumn(name = "ord")
    @Column(name = "allergen_id", length = 36)
    private List<String> allergens = new ArrayList<>();

    /**
     * Te vermijden producten (API.md §3, v0.1.22): product-ids uit de
     * productcatalogus (recipe-service, §4), zelfde conventie als
     * {@link User#getAvoidProducts()} — ondoorzichtig opgeslagen, nooit
     * gevalideerd.
     */
    @ElementCollection
    @CollectionTable(name = "child_avoid_products", joinColumns = @JoinColumn(name = "child_id"))
    @OrderColumn(name = "ord")
    @Column(name = "product_id", length = 36)
    private List<String> avoidProducts = new ArrayList<>();

    @Column(nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    @Column(nullable = false)
    private Instant updatedAt = Instant.now();

    protected ChildProfile() {
    }

    public ChildProfile(String id, String householdId, String name,
                        LocalDate birthDate, List<String> allergens,
                        List<String> avoidProducts) {
        this.id = id;
        this.householdId = householdId;
        this.name = name;
        this.birthDate = birthDate;
        this.allergens = allergens == null ? new ArrayList<>() : new ArrayList<>(allergens);
        this.avoidProducts = avoidProducts == null ? new ArrayList<>() : new ArrayList<>(avoidProducts);
    }

    public String getId() {
        return id;
    }

    public String getHouseholdId() {
        return householdId;
    }

    public String getName() {
        return name;
    }

    public void setName(String name) {
        this.name = name;
        this.updatedAt = Instant.now();
    }

    public LocalDate getBirthDate() {
        return birthDate;
    }

    public void setBirthDate(LocalDate birthDate) {
        this.birthDate = birthDate;
        this.updatedAt = Instant.now();
    }

    public String getScheduleRef() {
        return scheduleRef;
    }

    public void setScheduleRef(String scheduleRef) {
        this.scheduleRef = scheduleRef == null || scheduleRef.isBlank() ? null : scheduleRef;
        this.updatedAt = Instant.now();
    }

    public List<String> getAllergens() {
        return allergens;
    }

    public void setAllergens(List<String> allergens) {
        this.allergens = allergens == null ? new ArrayList<>() : new ArrayList<>(allergens);
        this.updatedAt = Instant.now();
    }

    public List<String> getAvoidProducts() {
        return avoidProducts;
    }

    public void setAvoidProducts(List<String> avoidProducts) {
        this.avoidProducts = avoidProducts == null ? new ArrayList<>() : new ArrayList<>(avoidProducts);
        this.updatedAt = Instant.now();
    }

    public Instant getCreatedAt() {
        return createdAt;
    }

    public Instant getUpdatedAt() {
        return updatedAt;
    }
}
