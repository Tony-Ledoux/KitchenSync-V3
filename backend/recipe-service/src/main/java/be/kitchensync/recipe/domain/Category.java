package be.kitchensync.recipe.domain;

import lombok.AllArgsConstructor;
import lombok.Getter;
import lombok.Setter;
import org.springframework.data.annotation.Id;
import org.springframework.data.mongodb.core.mapping.Document;

/**
 * Productcategorie uit de globale masterlist (API.md §4). De lijst is ge-seed
 * met 10 vaste categorieën en voor alle huishoudens identiek (alleen-lezen;
 * er is geen tenant-begrip).
 *
 * <p>{@code id} is een UUIDv4 (API.md §1-conventie — afwijkt bewust op de
 * allergen-slugs: producten en categorieën zijn een grotere, wisselbare set).
 * De app filtert op de id en toont de {@code name}.
 */
@Document(collection = "product_categories")
@Getter
@Setter
@AllArgsConstructor
public class Category {

    @Id
    private String id;

    private String name;

    /** Vaste weergavevolgorde voor UI-filters. */
    private int order;
}
