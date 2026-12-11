package be.kitchensync.auth.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Embeddable;

/**
 * Eigen allergenen van een user (API.md §3: {@code allergens: [{allergenId?, customText?}]},
 * veld = veld: allergenId verwijst naar de recipe-service masterlist, customText voor eigen termen).
 */
@Embeddable
public class AllergenRef {

    @Column(length = 36)
    private String allergenId;

    @Column(length = 200)
    private String customText;

    protected AllergenRef() {
    }

    public AllergenRef(String allergenId, String customText) {
        this.allergenId = allergenId;
        this.customText = customText;
    }

    public String getAllergenId() {
        return allergenId;
    }

    public String getCustomText() {
        return customText;
    }

    public void setAllergenId(String allergenId) {
        this.allergenId = allergenId;
    }

    public void setCustomText(String customText) {
        this.customText = customText;
    }
}
