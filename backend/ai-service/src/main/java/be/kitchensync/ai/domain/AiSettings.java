package be.kitchensync.ai.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import lombok.AllArgsConstructor;
import lombok.Getter;
import lombok.Setter;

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
@Getter
@Setter
@AllArgsConstructor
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

    /** JPA-only (reflection; Lombok genereert de rest). */
    protected AiSettings() {
    }
}
