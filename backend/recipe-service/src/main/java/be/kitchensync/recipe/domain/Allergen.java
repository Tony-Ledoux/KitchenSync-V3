package be.kitchensync.recipe.domain;

import lombok.AllArgsConstructor;
import lombok.Getter;
import lombok.Setter;
import org.springframework.data.annotation.Id;
import org.springframework.data.mongodb.core.mapping.Document;

import java.util.List;

/**
 * Allergene uit de globale masterlist (API.md §4). De lijst is ge-seed
 * met de EU-14 en voor alle huishoudens identiek.
 *
 * <p>{@code id} is een leesbare, stabiele slug (bv. {@code gluten}), géén
 * UUID — uitzondering op de UUID-conventie uit API.md §1, bewust gekozen
 * zodat allergenereferenties in profielen en recepten mensleesbaar en
 * deterministisch zijn.
 *
 * <p>{@code examples} = voorbeelden die de app als tooltip toont.
 */
@Document(collection = "allergens")
@Getter
@Setter
@AllArgsConstructor
public class Allergen {

    @Id
    private String id;

    private String name;

    private List<String> examples;

    /** Vaste weergavevolgorde (EU-14 volgorde) voor UI-dropdowns. */
    private int order;
}
