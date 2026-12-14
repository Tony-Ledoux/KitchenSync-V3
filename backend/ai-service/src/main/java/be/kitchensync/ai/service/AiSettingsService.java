package be.kitchensync.ai.service;

import be.kitchensync.ai.domain.AiSettings;
import be.kitchensync.ai.llm.LlmClient;
import be.kitchensync.ai.llm.ModelDto;
import be.kitchensync.ai.repository.AiSettingsRepository;
import be.kitchensync.ai.security.AiKeyCipher;
import be.kitchensync.ai.web.ApiException;
import be.kitchensync.ai.web.AiSettingsView;
import be.kitchensync.ai.web.SaveSettingsRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.util.List;

/**
 * Per-huishouden LLM-instelling (API.md §8, v0.1.21):
 * <ul>
 *   <li><b>OWNER</b> beheert: {@code PUT/DELETE /ai/settings} — de API-key
 *       wordt AES-256-GCM-versleuteld opgeslagen en nooit teruggegeven
 *       (alleen {@code keyPreview} = laatste 4 tekens);</li>
 *   <li><b>elk lid</b> leest: {@code GET /ai/settings} en
 *       {@code GET /ai/models} (de key wordt intern gedecodeerd en alleen
 *       als {@code Authorization}-header naar de provider verstuurd —
 *       nooit gelogd, nooit in de response);</li>
 *   <li>cascade: auth-service roept {@code /internal/households/{id}} aan
 *       → de rij verdwijnt.</li>
 * </ul>
 *
 * <p>Rollen uit de gateway-header {@code X-Household-Role} (API.md §2.3) —
 * nooit uit de body (AGENTS.md).
 */
@Service
public class AiSettingsService {

    private final AiSettingsRepository settings;
    private final AiKeyCipher cipher;
    private final LlmClient llm;

    public AiSettingsService(AiSettingsRepository settings, AiKeyCipher cipher, LlmClient llm) {
        this.settings = settings;
        this.cipher = cipher;
        this.llm = llm;
    }

    /** {@code GET /ai/settings} (elk lid): ingesteld? + veilige view. */
    @Transactional(readOnly = true)
    public AiSettingsView view(String householdId) {
        return settings.findById(householdId)
                .map(this::toView)
                .orElseGet(() -> new AiSettingsView(false, null, null, null));
    }

    /**
     * {@code PUT /ai/settings} (OWNER). [req.apiKey] leeg bij een latere
     * wijziging = de bestaande key blijft (de UI stuurt hem alleen mee bij
     * wijziging); bij het <b>eerste</b> opslaan is hij verplicht.
     */
    @Transactional
    public AiSettingsView save(String householdId, String role, SaveSettingsRequest req) {
        requireOwner(role);
        String baseUrl = req.baseUrl() == null ? "" : req.baseUrl().trim();
        if (!baseUrl.startsWith("http://") && !baseUrl.startsWith("https://")) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "De LLM-base URL moet met http:// of https:// beginnen "
                            + "(bijv. https://api.openai.com/v1).");
        }
        while (baseUrl.endsWith("/")) {
            baseUrl = baseUrl.substring(0, baseUrl.length() - 1);
        }

        AiSettings row = this.settings.findById(householdId)
                .orElseGet(() -> new AiSettings(householdId, null, null, null, null));
        if (req.apiKey() != null && !req.apiKey().isBlank()) {
            row.setApiKeyEnc(cipher.encrypt(req.apiKey().trim()));
        } else if (row.getApiKeyEnc() == null) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "De API-key is verplicht bij het eerste opslaan van de AI-instellingen.");
        }
        row.setBaseUrl(baseUrl);
        if (req.model() != null) {
            row.setModel(req.model().isBlank() ? null : req.model().trim());
        }
        row.setUpdatedAt(Instant.now());
        this.settings.save(row);
        return toView(row);
    }

    /** {@code DELETE /ai/settings} (OWNER): instelling (incl. key) wissen. */
    @Transactional
    public void delete(String householdId, String role) {
        requireOwner(role);
        settings.deleteByHouseholdId(householdId);
    }

    /**
     * {@code GET /ai/models} (elk lid): de key wordt <b>hier</b> gedecodeerd
     * en alleen als Bearer-header doorgegeven aan de provider (API.md §8:
     * nooit opslaan-van-de-ruwe-key, nooit loggen).
     */
    @Transactional(readOnly = true)
    public List<ModelDto> models(String householdId) {
        AiSettings row = this.settings.findById(householdId)
                .orElseThrow(() -> new ApiException(400, "LLM_CONFIG_MISSING",
                        "Dit huishouden heeft nog geen AI-instelling — de eigenaar moet eerst "
                                + "de LLM-base URL en API-key invullen bij de instellingen."));
        String apiKey = cipher.decrypt(row.getApiKeyEnc());
        return llm.listModels(row.getBaseUrl(), apiKey);
    }

    /**
     * Cascade (auth-service → {@code DELETE /internal/households/{id}},
     * API.md §3): alle AI-data van het huishouden — de gecodeerde key
     * incl. — verdwijnt definitief.
     */
    @Transactional
    public void deleteHouseholdData(String householdId) {
        settings.deleteByHouseholdId(householdId);
    }

    // ── Helpers ─────────────────────────────────────────────────────────

    private void requireOwner(String role) {
        if (role == null || !"OWNER".equalsIgnoreCase(role)) {
            throw new ApiException(403, "FORBIDDEN",
                    "Alleen de eigenaar van het huishouden kan de AI-instellingen wijzigen.");
        }
    }

    private AiSettingsView toView(AiSettings settings) {
        String preview;
        try {
            String key = cipher.decrypt(settings.getApiKeyEnc());
            preview = key.length() >= 8 ? "••••" + key.substring(key.length() - 4) : "••••";
        } catch (RuntimeException e) {
            // Master-key gewijzigd (rotatie) of corrupte rij: instelling staat,
            // maar de key is onleesbaar — geen preview, géén details lekken.
            preview = null;
        }
        return new AiSettingsView(true, settings.getBaseUrl(), settings.getModel(), preview);
    }
}
