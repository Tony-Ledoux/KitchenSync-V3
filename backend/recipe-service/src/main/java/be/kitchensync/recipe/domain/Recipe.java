package be.kitchensync.recipe.domain;

import lombok.AllArgsConstructor;
import lombok.Getter;
import lombok.Setter;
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
 *       (PATCH/DELETE → 404); géén fork-mogelijkheid (v0.1.31: fork-actie
 *       verwijderd — globale recepten blijven alleen-lezen te bekijken).</li>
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
@Getter
@Setter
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

    private Instant createdAt;
    private Instant updatedAt;

    /** JPA/Mongo-only (reflection; Lombok genereert de rest). */
    public Recipe() {
    }

    /** File-ref met het moment waarop de foto in de galerij kwam. */
    @Getter
    @Setter
    @AllArgsConstructor
    public static class PhotoRef {
        private String ref;
        private Instant createdAt;

        /** Mongo-only (reflection). */
        public PhotoRef() {
        }
    }

    /**
     * Ingrediënt: een product uit de catalogus ({@code productId}) óf een
     * vrije naam ({@code customName}) — beide optioneel, maar <b>één van de
     * twee is verplicht</b> (gecheckt door de service).
     */
    @Getter
    @Setter
    @AllArgsConstructor
    public static class Ingredient {
        /** Product-id (catalogus §4); {@code null} bij {@code customName}. */
        private String productId;

        /** Vrije-tekstnaam; {@code null} bij {@code productId}. */
        private String customName;

        private double quantity;

        private String unit;

        /** Mongo-only (reflection). */
        public Ingredient() {
        }
    }
}
