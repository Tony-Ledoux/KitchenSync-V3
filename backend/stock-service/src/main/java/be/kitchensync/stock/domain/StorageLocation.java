package be.kitchensync.stock.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import jakarta.persistence.UniqueConstraint;

import java.time.Instant;

/**
 * Opslaglocatie per huishouden (API.md §6: {@code StorageLocation}).
 *
 * <p>Een huishouden heeft meerdere locaties (ijskast, vriezer, kast, …);
 * voorraaditems wijzen erop via {@code InventoryItem.locationId}. De
 * tenant-context komt uitsluitend uit de gateway-header {@code X-Household-Id}
 * (AGENTS.md) — de body draagt hem nooit.
 */
@Entity
@Table(name = "storage_locations", uniqueConstraints = @UniqueConstraint(
        name = "uq_location_name_room",
        columnNames = {"household_id", "name", "physical_location"}))
public class StorageLocation {

    @Id
    @Column(length = 36)
    private String id;

    @Column(name = "household_id", nullable = false, length = 36)
    private String householdId;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private LocationType type;

    @Column(nullable = false, length = 100)
    private String name;

    /**
     * Fysieke ruimte waarin het toestel staat (bv. "keuken", "gang",
     * "bijkeuken"). Samen met {@code name} vormt dit de unieke identiteit van
     * de locatie binnen het huishouden (v0.1.19): dezelfde <b>naam</b> mag wél
     * in <b>verschillende</b> ruimtes, maar in dezelfde ruimte niet.
     */
    @Column(name = "physical_location", nullable = false, length = 100)
    private String physicalLocation;

    @Column(nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    @Column(nullable = false)
    private Instant updatedAt = Instant.now();

    protected StorageLocation() {
    }

    public StorageLocation(String id, String householdId, LocationType type,
                           String name, String physicalLocation) {
        this.id = id;
        this.householdId = householdId;
        this.type = type;
        this.name = name;
        this.physicalLocation = physicalLocation;
    }

    public String getId() {
        return id;
    }

    public String getHouseholdId() {
        return householdId;
    }

    public LocationType getType() {
        return type;
    }

    public void setType(LocationType type) {
        this.type = type;
        this.updatedAt = Instant.now();
    }

    public String getName() {
        return name;
    }

    public void setName(String name) {
        this.name = name;
        this.updatedAt = Instant.now();
    }

    public String getPhysicalLocation() {
        return physicalLocation;
    }

    public void setPhysicalLocation(String physicalLocation) {
        this.physicalLocation = (physicalLocation == null || physicalLocation.isBlank())
                ? null
                : physicalLocation.trim();
        this.updatedAt = Instant.now();
    }

    public Instant getCreatedAt() {
        return createdAt;
    }

    public Instant getUpdatedAt() {
        return updatedAt;
    }
}
