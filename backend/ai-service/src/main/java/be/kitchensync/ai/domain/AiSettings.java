package be.kitchensync.ai.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

import java.time.Instant;

/**
 * LLM-instelling per huishouden (API.md §8, v0.1.21): één rij per huishouden.
 * Alleen de API-key is gecodeerd ({@link #apiKeyEnc}: AES-256-GCM, zie
 * {@code be.kitchensync.ai.security.AiKeyCipher}) — {@code baseUrl} en
 * {@code model} zijn géén secrets.
 *
 * <p>De ruwe key staat **nooit** in deze tabel (AGENTS.md: geen secrets in
 * de repo — en evenmin in cleartext in de DB).
 */
@Entity
@Table(name = "ai_settings")
public class AiSettings {

    @Id
    @Column(name = "household_id")
    private String householdId;

    @Column(name = "base_url", nullable = false)
    private String baseUrl;

    /** Gecodeerde API-key: base64(iv ‖ ciphertext ‖ GCM-tag). */
    @Column(name = "api_key_enc", nullable = false, length = 1024)
    private String apiKeyEnc;

    @Column(name = "model")
    private String model;

    @Column(name = "updated_at")
    private Instant updatedAt;

    /** JPA-only. */
    protected AiSettings() {
    }

    public AiSettings(String householdId, String baseUrl, String apiKeyEnc,
                       String model, Instant updatedAt) {
        this.householdId = householdId;
        this.baseUrl = baseUrl;
        this.apiKeyEnc = apiKeyEnc;
        this.model = model;
        this.updatedAt = updatedAt;
    }

    public String getHouseholdId() {
        return householdId;
    }

    public void setHouseholdId(String householdId) {
        this.householdId = householdId;
    }

    public String getBaseUrl() {
        return baseUrl;
    }

    public void setBaseUrl(String baseUrl) {
        this.baseUrl = baseUrl;
    }

    public String getApiKeyEnc() {
        return apiKeyEnc;
    }

    public void setApiKeyEnc(String apiKeyEnc) {
        this.apiKeyEnc = apiKeyEnc;
    }

    public String getModel() {
        return model;
    }

    public void setModel(String model) {
        this.model = model;
    }

    public Instant getUpdatedAt() {
        return updatedAt;
    }

    public void setUpdatedAt(Instant updatedAt) {
        this.updatedAt = updatedAt;
    }
}
