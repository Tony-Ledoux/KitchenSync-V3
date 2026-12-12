package be.kitchensync.recipe.domain;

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
public class Allergen {

    @Id
    private String id;

    private String name;

    private List<String> examples;

    /** Vaste weergavevolgorde (EU-14 volgorde) voor UI-dropdowns. */
    private int order;

    public Allergen() {
        // voor Spring Data
    }

    public Allergen(String id, String name, List<String> examples, int order) {
        this.id = id;
        this.name = name;
        this.examples = examples;
        this.order = order;
    }

    public String getId() {
        return id;
    }

    public void setId(String id) {
        this.id = id;
    }

    public String getName() {
        return name;
    }

    public void setName(String name) {
        this.name = name;
    }

    public List<String> getExamples() {
        return examples;
    }

    public void setExamples(List<String> examples) {
        this.examples = examples;
    }

    public int getOrder() {
        return order;
    }

    public void setOrder(int order) {
        this.order = order;
    }
}
