package be.kitchensync.recipe.domain;

import org.springframework.data.annotation.Id;
import org.springframework.data.mongodb.core.mapping.Document;

import java.time.Instant;
import java.util.List;

/**
 * Recept (API.md §4).
 *
 * <p>Beide eigenaarschappen in één collectie (zelfde patroon als {@link Product}):
 * <ul>
 *   <li>{@code householdId == null} → <b>globaal</b>: alleen-lezen voor de app
 *       (PATCH/DELETE → 404); te <b>forken</b> naar een huishouden
 *       ({@code POST /recipes/{id}/fork} → nieuw id, {@code originRecipeId} = bron).</li>
 *   <li>{@code householdId != null} → <b>huishoud-eigen</b>: door dat huishouden
 *       edit/deletable; verwijderen is <b>hard</b> — foto's blijven in de
 *       file-storage staan tot GC (contract §4: "foto's blijven in storage tot GC").</li>
 * </ul>
 *
 * <p>{@code photoRefs}/{@code mainPhotoRef} zijn file-refs (file-service,
 * {@code POST /files} scope {@code recipes}) — de bytes wonen daar, hier alleen
 * de referenties. {@code ingredients} slaan product-ids uit de catalogus op
 * (ondoorzichtig, §4) of een vrije {@code customName}; de app mapt id → product
 * via de catalogus-API.
 *
 * <p>Geen {@code deletedAt}: in tegenstelling tot producten worden recepten
 * hard verwijderd (het contract kent géén soft-delete-flag voor recepten;
 * geplande maaltijden bewaren de receptnaam als snapshot).
 */
@Document(collection = "recipes")
public class Recipe {

    @Id
    private String id;

    /** {@code null} = globaal (alleen-lezen); anders huishoud-eigen. */
    private String householdId;

    private String name;

    /** Optionele omschrijving (vrije tekst). */
    private String description;

    /**
     * Geregelde categorie (API.md §4, v0.1.26): één van de vaste
     * {@link RecipeCategory}-slugs ({@code hoofdmaaltijd}, {@code snack},
     * {@code dessert}, {@code drank}, {@code andere}); {@code null} =
     * niet (meer) gecategoriseerd.
     */
    private String category;

    /** Galerij: file-refs met het moment waarop ze in de galerij kwamen. */
    private List<PhotoRef> photoRefs;

    /** De "hoofd"-foto (één van {@code photoRefs}); {@code null} = géén. */
    private String mainPhotoRef;

    /** Ingrediënten in invoergewenste volgorde. */
    private List<Ingredient> ingredients;

    /** Bereidingsstappen in uitvoervolgorde. */
    private List<String> steps;

    /** Aantal porties (app-standaard 2 als afwezig; zie {@code recipe.default-portions}). */
    private Integer portions;

    /** Voorbereidingstijd in minuten (optioneel). */
    private Integer prepMinutes;

    /** Kook-/bak-tijd in minuten (optioneel). */
    private Integer cookMinutes;

    /** Herkomstlink bij fork van een globaal recept (id van de bron). */
    private String originRecipeId;

    private Instant createdAt;
    private Instant updatedAt;

    public Recipe() {
        // voor Spring Data
    }

    /** File-ref met het moment waarop de foto in de galerij kwam. */
    public static class PhotoRef {
        private String ref;
        private Instant createdAt;

        public PhotoRef() {
        }

        public PhotoRef(String ref, Instant createdAt) {
            this.ref = ref;
            this.createdAt = createdAt;
        }

        public String getRef() {
            return ref;
        }

        public void setRef(String ref) {
            this.ref = ref;
        }

        public Instant getCreatedAt() {
            return createdAt;
        }

        public void setCreatedAt(Instant createdAt) {
            this.createdAt = createdAt;
        }
    }

    /**
     * Ingrediënt: een product uit de catalogus ({@code productId}) óf een
     * vrije naam ({@code customName}) — beide optioneel, maar <b>één van de
     * twee is verplicht</b> (gecheckt door de service).
     */
    public static class Ingredient {
        /** Product-id (catalogus §4); {@code null} bij {@code customName}. */
        private String productId;

        /** Vrije-tekstnaam; {@code null} bij {@code productId}. */
        private String customName;

        private double quantity;

        private String unit;

        public Ingredient() {
        }

        public Ingredient(String productId, String customName, double quantity, String unit) {
            this.productId = productId;
            this.customName = customName;
            this.quantity = quantity;
            this.unit = unit;
        }

        public String getProductId() {
            return productId;
        }

        public void setProductId(String productId) {
            this.productId = productId;
        }

        public String getCustomName() {
            return customName;
        }

        public void setCustomName(String customName) {
            this.customName = customName;
        }

        public double getQuantity() {
            return quantity;
        }

        public void setQuantity(double quantity) {
            this.quantity = quantity;
        }

        public String getUnit() {
            return unit;
        }

        public void setUnit(String unit) {
            this.unit = unit;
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

    public String getDescription() {
        return description;
    }

    public void setDescription(String description) {
        this.description = description;
    }

    public String getCategory() {
        return category;
    }

    public void setCategory(String category) {
        this.category = category;
    }

    public List<PhotoRef> getPhotoRefs() {
        return photoRefs;
    }

    public void setPhotoRefs(List<PhotoRef> photoRefs) {
        this.photoRefs = photoRefs;
    }

    public String getMainPhotoRef() {
        return mainPhotoRef;
    }

    public void setMainPhotoRef(String mainPhotoRef) {
        this.mainPhotoRef = mainPhotoRef;
    }

    public List<Ingredient> getIngredients() {
        return ingredients;
    }

    public void setIngredients(List<Ingredient> ingredients) {
        this.ingredients = ingredients;
    }

    public List<String> getSteps() {
        return steps;
    }

    public void setSteps(List<String> steps) {
        this.steps = steps;
    }

    public Integer getPortions() {
        return portions;
    }

    public void setPortions(Integer portions) {
        this.portions = portions;
    }

    public Integer getPrepMinutes() {
        return prepMinutes;
    }

    public void setPrepMinutes(Integer prepMinutes) {
        this.prepMinutes = prepMinutes;
    }

    public Integer getCookMinutes() {
        return cookMinutes;
    }

    public void setCookMinutes(Integer cookMinutes) {
        this.cookMinutes = cookMinutes;
    }

    public String getOriginRecipeId() {
        return originRecipeId;
    }

    public void setOriginRecipeId(String originRecipeId) {
        this.originRecipeId = originRecipeId;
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
