package be.kitchensync.planning.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Index;
import jakarta.persistence.Table;

import java.time.Instant;

/**
 * Boodschappenlijst-item (API.md §5, v0.1.34).
 *
 * <p>Één <b>gezamenlijke</b> lijst per huishouden — elk lid mag schrijven
 * (géén OWNER-grenzen). {@code checked} = afgevinkt door iemand;
 * {@code checkedBy} = het profiel (userId óf childId) dat het laatst
 * vinkte, {@code null} = nog niet (opnieuw) afgevinkt.
 * {@code addedBy} = wie het item (her)toevoegde.
 *
 * <p>{@code quantity}/{@code unit} zijn optioneel en volgen de
 * structuurde-hoeveelheid-conventie van §6 (v0.1.32): een getal + een
 * statische eenheid. Zonder eenheid = een gewone rij tekst ("melk").
 *
 * <p>Duplikaat-rijen zijn toegestaan (een echt boodschappenlijstje);
 * er staat daarom géén unique-constraint op de naam. Sortering =
 * {@code createdAt} (oude eerst); de app mag gecheckte items naar beneden
 * sorteren.
 */
@Entity
@Table(name = "shopping_list_items", indexes = {
        @Index(name = "idx_shopping_household_created",
                columnList = "household_id, created_at")
})
public class ShoppingListItem {

    @Id
    @Column(length = 36)
    private String id;

    @Column(name = "household_id", nullable = false, length = 36)
    private String householdId;

    @Column(nullable = false, length = 100)
    private String name;

    @Column
    private Double quantity;

    @Column(length = 50)
    private String unit;

    @Column(nullable = false)
    private boolean checked = false;

    /** Profiel-id die het laatste afvinkte; {@code null} = niet (opnieuw) afgevinkt. */
    @Column(name = "checked_by", length = 36)
    private String checkedBy;

    /** Profiel-id van wie het item (her)toevoegde. */
    @Column(name = "added_by", nullable = false, length = 36)
    private String addedBy;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;

    @Column(name = "updated_at", nullable = false)
    private Instant updatedAt;

    protected ShoppingListItem() {
    }

    public ShoppingListItem(String id, String householdId, String name,
                            Double quantity, String unit, String addedBy) {
        this.id = id;
        this.householdId = householdId;
        this.name = name;
        this.quantity = quantity;
        this.unit = unit;
        this.checked = false;
        this.checkedBy = null;
        this.addedBy = addedBy;
        this.createdAt = Instant.now();
        this.updatedAt = this.createdAt;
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

    public Double getQuantity() {
        return quantity;
    }

    public void setQuantity(Double quantity) {
        this.quantity = quantity;
        this.updatedAt = Instant.now();
    }

    public String getUnit() {
        return unit;
    }

    public void setUnit(String unit) {
        this.unit = unit;
        this.updatedAt = Instant.now();
    }

    public boolean isChecked() {
        return checked;
    }

    public void setChecked(boolean checked) {
        this.checked = checked;
        this.updatedAt = Instant.now();
    }

    public String getCheckedBy() {
        return checkedBy;
    }

    public void setCheckedBy(String checkedBy) {
        this.checkedBy = checkedBy;
        this.updatedAt = Instant.now();
    }

    public String getAddedBy() {
        return addedBy;
    }

    public void setAddedBy(String addedBy) {
        this.addedBy = addedBy;
        this.updatedAt = Instant.now();
    }

    public Instant getCreatedAt() {
        return createdAt;
    }

    public Instant getUpdatedAt() {
        return updatedAt;
    }
}
