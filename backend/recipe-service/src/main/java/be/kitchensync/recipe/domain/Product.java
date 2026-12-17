package be.kitchensync.recipe.domain;

import org.springframework.data.annotation.Id;
import org.springframework.data.mongodb.core.mapping.Document;

import java.time.Instant;
import java.util.List;

/**
 * Product uit de productcatalogus (API.md §4).
 *
 * <p>Beide eigenaarschappen in één collectie (zelfde patroon als {@code Recipe}):
 * <ul>
 *   <li>{@code householdId == null} → <b>globaal</b>: ge-seed, alleen-lezen
 *       voor de app (PATCH/DELETE → 404), nooit soft-gedelete.</li>
 *   <li>{@code householdId != null} → <b>huishoud-eigen</b>: door dat
 *       huishouden edit/deletable; verwijderen is <b>soft</b>
 *       ({@code deletedAt} gevuld) zodat opgeslagen referenties (profiel,
 *       voorraad, recepten) niet drijven.</li>
 * </ul>
 *
 * <p>{@code id} is een UUIDv4 (API.md §1). {@code category} verwijst naar de
 * globale {@link Category}-masterlist (zelfde domein, géén cross-service
 * validatie nodig). {@code allergens} = EU-14-slugs uit {@code Allergen}.
 *
 * <p>Eenheden: {@code unit} = basis-eenheid (standaard voor recepten/voorraad),
 * {@code units} = optionele verpakkingsvarianten met conversie naar die basis
 * (bv. kaas: basis {@code gram}, optie "pakje" = 250 g = 10 sneetjes). De app
 * toont ze als invoer-suggesties; de voorraad (API.md §6, v0.1.32) gebruikt
 * dezelfde structuurde hoeveelheid (getal + statische eenheid per item).
 *
 * <p>{@code storageRules} = ISO-8601-durations (bv. {@code P7D}) per
 * locatietype ({@code kast}/{@code ijskast}/{@code diepvries}) — een
 * <b>voorstel</b> voor de vervaldatum in de UI, de gebruiker kan altijd anders
 * kiezen. Ontbreekt = géén regel.
 */
@Document(collection = "products")
public class Product {

    @Id
    private String id;

    /** {@code null} = globaal (ge-seed, alleen-lezen); anders huishoud-eigen. */
    private String householdId;

    private String name;

    /** UUID van de (globale) categorie. */
    private String category;

    /** Basis-eenheid, bv. {@code liter}, {@code gram}, {@code stuk}. */
    private String unit;

    /** Optionele alternatieve eenheidsopties (verpakkingen). */
    private List<UnitOption> units;

    /** EU-14 allergen-slugs (leeg = allergenvrij). */
    private List<String> allergens;

    /** File-ref (bv. {@code files/public/catalog/melk.png}). */
    private String photoRef;

    /** Opslagregels per locatietype (ISO-8601), leeg = géén regels. */
    private StorageRules storageRules;

    /** Soft-delete (alleen huishoud-producten); {@code null} = actief. */
    private Instant deletedAt;

    private Instant createdAt;
    private Instant updatedAt;

    public Product() {
        // voor Spring Data
    }

    /** Eén eenheidsoptie met conversie naar de basis-eenheid van het product. */
    public static class UnitOption {
        private String name;
        private double baseAmount;
        private String baseUnit;

        public UnitOption() {
        }

        public UnitOption(String name, double baseAmount, String baseUnit) {
            this.name = name;
            this.baseAmount = baseAmount;
            this.baseUnit = baseUnit;
        }

        public String getName() {
            return name;
        }

        public void setName(String name) {
            this.name = name;
        }

        public double getBaseAmount() {
            return baseAmount;
        }

        public void setBaseAmount(double baseAmount) {
            this.baseAmount = baseAmount;
        }

        public String getBaseUnit() {
            return baseUnit;
        }

        public void setBaseUnit(String baseUnit) {
            this.baseUnit = baseUnit;
        }
    }

    /**
     * Opslagregels (API.md §4).
     *
     * <p>Structuur:
     * <ul>
     *   <li>{@code preferred} — de voorkeurslocatie voor gesloten producten
     *       (UI-suggestie; een van {@code KAST}/{@code IJSKAST}/{@code DIEPVRIEZER}).</li>
     *   <li>{@code closed} — Map {@code LocationType → String}: toegestane
     *       locaties voor <b>gesloten</b> producten. Waarde = {@code "EXP"}
     *       (tot en met de fabrieksvervaldatum) of een ISO-8601-duration
     *       (bv. {@code P3M}) vanaf het moment van plaatsen.
     *       <b>Afwezige key = mag er níét.</b></li>
     *   <li>{@code open} — Map {@code LocationType → String}: toegestane
     *       locaties <b>na het openen</b>; ISO-8601-duration vanaf het
     *       moment van openen. Gekapt door de fabrieksvervaldatum
     *       ({@code min(openen + duur, exp)}). Ontbreekt = product heeft
     *       géén open-toestand (aardappelen, eieren, …).</li>
     * </ul>
     */
    public static class StorageRules {
        private LocationType preferred;
        /** Gesloten: toegestane locaties + duur (EXP of ISO-8601). */
        private java.util.Map<LocationType, String> closed;
        /** Open: toegestane locaties + duur vanaf openen (ISO-8601, exp-gekapt). */
        private java.util.Map<LocationType, String> open;

        public StorageRules() {
        }

        public StorageRules(LocationType preferred,
                            java.util.Map<LocationType, String> closed,
                            java.util.Map<LocationType, String> open) {
            this.preferred = preferred;
            this.closed = closed;
            this.open = open;
        }

        public LocationType getPreferred() {
            return preferred;
        }

        public void setPreferred(LocationType preferred) {
            this.preferred = preferred;
        }

        public java.util.Map<LocationType, String> getClosed() {
            return closed;
        }

        public void setClosed(java.util.Map<LocationType, String> closed) {
            this.closed = closed;
        }

        public java.util.Map<LocationType, String> getOpen() {
            return open;
        }

        public void setOpen(java.util.Map<LocationType, String> open) {
            this.open = open;
        }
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

    public String getName() {
        return name;
    }

    public void setName(String name) {
        this.name = name;
    }

    public String getCategory() {
        return category;
    }

    public void setCategory(String category) {
        this.category = category;
    }

    public String getUnit() {
        return unit;
    }

    public void setUnit(String unit) {
        this.unit = unit;
    }

    public List<UnitOption> getUnits() {
        return units;
    }

    public void setUnits(List<UnitOption> units) {
        this.units = units;
    }

    public List<String> getAllergens() {
        return allergens;
    }

    public void setAllergens(List<String> allergens) {
        this.allergens = allergens;
    }

    public String getPhotoRef() {
        return photoRef;
    }

    public void setPhotoRef(String photoRef) {
        this.photoRef = photoRef;
    }

    public StorageRules getStorageRules() {
        return storageRules;
    }

    public void setStorageRules(StorageRules storageRules) {
        this.storageRules = storageRules;
    }

    public Instant getDeletedAt() {
        return deletedAt;
    }

    public void setDeletedAt(Instant deletedAt) {
        this.deletedAt = deletedAt;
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
