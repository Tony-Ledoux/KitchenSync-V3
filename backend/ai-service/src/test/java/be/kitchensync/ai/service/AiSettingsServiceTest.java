package be.kitchensync.ai.service;

import be.kitchensync.ai.domain.AiSettings;
import be.kitchensync.ai.llm.LlmClient;
import be.kitchensync.ai.llm.ModelDto;
import be.kitchensync.ai.repository.AiSettingsRepository;
import be.kitchensync.ai.security.AiKeyCipher;
import be.kitchensync.ai.web.ApiException;
import be.kitchensync.ai.web.AiSettingsView;
import be.kitchensync.ai.web.SaveSettingsRequest;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * Unit-tests voor de per-huishouden LLM-instelling (API.md §8, v0.1.21):
 * rolregels (OWNER beheert, elk lid leest), validatie en dat de ruwe
 * API-key <b>nooit</b> in de opslag terechtkomt (alleen de gecodeerde
 * waarde van {@link AiKeyCipher}).
 */
@ExtendWith(MockitoExtension.class)
class AiSettingsServiceTest {

    private static final String MASTER_KEY =
            "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    private static final String HH = "hh-1";

    @Mock
    AiSettingsRepository repository;
    @Mock
    LlmClient llm;

    AiKeyCipher cipher = new AiKeyCipher(MASTER_KEY);
    AiSettingsService service;

    @BeforeEach
    void setUp() {
        service = new AiSettingsService(repository, cipher, llm);
    }

    /** Rij-factory voor de tests (de no-args-constructor is JPA-only/protected). */
    private AiSettings settingsRow(String baseUrl, String apiKey, String model) {
        return new AiSettings(HH, baseUrl, cipher.encrypt(apiKey), model, null);
    }

    // ── GET /ai/settings ───────────────────────────────────────────────

    @Test
    void viewIsUnconfiguredWhenNoRowExists() {
        when(repository.findById(HH)).thenReturn(Optional.empty());

        AiSettingsView view = service.view(HH);

        assertThat(view.configured()).isFalse();
        assertThat(view.baseUrl()).isNull();
        assertThat(view.keyPreview()).isNull();
    }

    @Test
    void viewExposesKeyPreviewButNeverTheRawKey() {
        AiSettings row = settingsRow("https://api.openai.com/v1", "sk-abcdef1234", "gpt-4o");
        when(repository.findById(HH)).thenReturn(Optional.of(row));

        AiSettingsView view = service.view(HH);

        assertThat(view.configured()).isTrue();
        assertThat(view.baseUrl()).isEqualTo("https://api.openai.com/v1");
        assertThat(view.model()).isEqualTo("gpt-4o");
        assertThat(view.keyPreview()).isEqualTo("••••1234");
        assertThat(view.toString()).doesNotContain("sk-abcdef1234");
    }

    // ── PUT /ai/settings ───────────────────────────────────────────────

    @Test
    void saveRequiresOwnerRole() {
        assertThatThrownBy(() -> service.save(HH, "MEMBER",
                new SaveSettingsRequest("https://api.openai.com/v1", "sk-1", null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> {
                    ApiException api = (ApiException) ex;
                    assertThat(api.getStatus()).isEqualTo(403);
                    assertThat(api.getCode()).isEqualTo("FORBIDDEN");
                });
        verify(repository, never()).save(any(AiSettings.class));
    }

    @Test
    void saveRejectsBaseUrlWithoutScheme() {
        assertThatThrownBy(() -> service.save(HH, "OWNER",
                new SaveSettingsRequest("api.openai.com/v1", "sk-1", null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> {
                    ApiException api = (ApiException) ex;
                    assertThat(api.getStatus()).isEqualTo(400);
                    assertThat(api.getCode()).isEqualTo("VALIDATION_ERROR");
                });
        verify(repository, never()).save(any(AiSettings.class));
    }

    @Test
    void firstSaveRequiresApiKey() {
        when(repository.findById(HH)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> service.save(HH, "OWNER",
                new SaveSettingsRequest("https://api.openai.com/v1", null, null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> {
                    ApiException api = (ApiException) ex;
                    assertThat(api.getStatus()).isEqualTo(400);
                    assertThat(api.getCode()).isEqualTo("VALIDATION_ERROR");
                });
    }

    @Test
    void saveStoresOnlyTheEncodedKeyAndTrimsValues() {
        when(repository.findById(HH)).thenReturn(Optional.empty());

        AiSettingsView view = service.save(HH, "OWNER",
                new SaveSettingsRequest("  https://api.openai.com/v1/  ", "  sk-abcdef1234  ", "  gpt-4o "));

        ArgumentCaptor<AiSettings> captor = ArgumentCaptor.forClass(AiSettings.class);
        verify(repository).save(captor.capture());
        AiSettings stored = captor.getValue();
        assertThat(stored.getHouseholdId()).isEqualTo(HH);
        assertThat(stored.getBaseUrl()).isEqualTo("https://api.openai.com/v1");
        assertThat(stored.getModel()).isEqualTo("gpt-4o");
        // De ruwe key staat NIET in de rij — alleen de gecodeerde waarde:
        assertThat(stored.getApiKeyEnc()).doesNotContain("sk-abcdef1234");
        assertThat(cipher.decrypt(stored.getApiKeyEnc())).isEqualTo("sk-abcdef1234");
        // En de response bevat ook geen ruwe key:
        assertThat(view.toString()).doesNotContain("sk-abcdef1234");
        assertThat(view.keyPreview()).isEqualTo("••••1234");
    }

    @Test
    void laterSaveWithoutKeyKeepsExistingKey() {
        AiSettings existing = settingsRow("https://api.openai.com/v1", "sk-oude-key-9876", "gpt-4o");
        when(repository.findById(HH)).thenReturn(Optional.of(existing));

        AiSettingsView view = service.save(HH, "OWNER",
                new SaveSettingsRequest("https://api.openai.com/v1", null, "o1"));

        verify(repository).save(existing);
        assertThat(cipher.decrypt(existing.getApiKeyEnc())).isEqualTo("sk-oude-key-9876");
        assertThat(view.model()).isEqualTo("o1");
    }

    @Test
    void saveBlankModelClearsModel() {
        AiSettings existing = settingsRow("https://api.openai.com/v1", "sk-abcdef1234", "gpt-4o");
        when(repository.findById(HH)).thenReturn(Optional.of(existing));

        service.save(HH, "OWNER",
                new SaveSettingsRequest("https://api.openai.com/v1", null, " "));

        assertThat(existing.getModel()).isNull();
    }

    // ── DELETE /ai/settings ────────────────────────────────────────────

    @Test
    void deleteRequiresOwnerRole() {
        assertThatThrownBy(() -> service.delete(HH, "MEMBER"))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> {
                    ApiException api = (ApiException) ex;
                    assertThat(api.getStatus()).isEqualTo(403);
                    assertThat(api.getCode()).isEqualTo("FORBIDDEN");
                });
        verify(repository, never()).deleteByHouseholdId(anyString());
    }

    @Test
    void deleteRemovesTheRowIncludingEncodedKey() {
        service.delete(HH, "OWNER");
        verify(repository).deleteByHouseholdId(HH);
    }

    // ── GET /ai/models ─────────────────────────────────────────────────

    @Test
    void modelsRequireAStoredConfiguration() {
        when(repository.findById(HH)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> service.models(HH))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> {
                    ApiException api = (ApiException) ex;
                    assertThat(api.getStatus()).isEqualTo(400);
                    assertThat(api.getCode()).isEqualTo("LLM_CONFIG_MISSING");
                });
    }

    @Test
    void modelsDecryptsStoredKeyOnlyForTheProviderCall() {
        AiSettings row = settingsRow("https://api.openai.com/v1", "sk-abcdef1234", null);
        when(repository.findById(HH)).thenReturn(Optional.of(row));
        when(llm.listModels(eq("https://api.openai.com/v1"), eq("sk-abcdef1234")))
                .thenReturn(List.of(new ModelDto("gpt-4o", "openai")));

        List<ModelDto> models = service.models(HH);

        assertThat(models).containsExactly(new ModelDto("gpt-4o", "openai"));
        verify(llm).listModels("https://api.openai.com/v1", "sk-abcdef1234");
    }

    // ── cascade (auth-service) ─────────────────────────────────────────

    @Test
    void deleteHouseholdDataRemovesEverything() {
        service.deleteHouseholdData(HH);
        verify(repository).deleteByHouseholdId(HH);
    }
}
