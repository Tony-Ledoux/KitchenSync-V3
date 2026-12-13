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
 * Account-houder (API.md §3). Gebruikers hebben géén eigen huishouden —
 * lidmaatschap wonen in {@link Membership}.
 */
@Entity
@Table(name = "users")
public class User {

    @Id
    @Column(length = 36)
    private String id;

    /** Genormaliseerd (trim + lowercase) — unieke inlog-identiteit. */
    @Column(nullable = false, unique = true, length = 320)
    private String email;

    /** BCrypt-hash; het plaintext-wachtwoord leeft nooit in de DB. */
    @Column(nullable = false, length = 100)
    private String passwordHash;

    @Column(length = 200)
    private String name;

    /** Ref naar file-service (avatar). */
    @Column(length = 200)
    private String avatarRef;

    /** Optionele geboortedatum (API.md §3 `PATCH /auth/me`); null = niet opgegeven. */
    @Column(name = "birth_date")
    private LocalDate birthDate;

    @ElementCollection
    @CollectionTable(name = "user_allergens", joinColumns = @JoinColumn(name = "user_id"))
    @OrderColumn(name = "ord")
    @Column(name = "allergen_id", length = 36)
    private List<String> allergens = new ArrayList<>();

    /**
     * Te vermijden producten (API.md §3, v0.1.16): product-ids uit de
     * productcatalogus (recipe-service, §4). Het profiel is huishoudens-onafhankelijk
     * (geen {@code householdId}) → in de praktijk alleen <b>globale</b>
     * product-ids; de ids worden ondoorzichtig opgeslagen en nooit
     * gevalideerd (zelfde conventie als {@link #allergens}).
     */
    @ElementCollection
    @CollectionTable(name = "user_avoid_products", joinColumns = @JoinColumn(name = "user_id"))
    @OrderColumn(name = "ord")
    @Column(name = "product_id", length = 36)
    private List<String> avoidProducts = new ArrayList<>();

    @Column(nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    @Column(nullable = false)
    private Instant updatedAt = Instant.now();

    protected User() {
    }

    public User(String id, String email, String passwordHash, String name) {
        this.id = id;
        this.email = email;
        this.passwordHash = passwordHash;
        this.name = name;
    }

    public String getId() {
        return id;
    }

    public String getEmail() {
        return email;
    }

    public String getPasswordHash() {
        return passwordHash;
    }

    public String getName() {
        return name;
    }

    public void setName(String name) {
        this.name = name;
        this.updatedAt = Instant.now();
    }

    public String getAvatarRef() {
        return avatarRef;
    }

    public void setAvatarRef(String avatarRef) {
        this.avatarRef = avatarRef;
        this.updatedAt = Instant.now();
    }

    public LocalDate getBirthDate() {
        return birthDate;
    }

    public void setBirthDate(LocalDate birthDate) {
        this.birthDate = birthDate;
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

    public void changeEmail(String email) {
        this.email = email;
        this.updatedAt = Instant.now();
    }

    public void changePasswordHash(String hash) {
        this.passwordHash = hash;
        this.updatedAt = Instant.now();
    }

    public void touch() {
        this.updatedAt = Instant.now();
    }

    public Instant getCreatedAt() {
        return createdAt;
    }

    public Instant getUpdatedAt() {
        return updatedAt;
    }
}
