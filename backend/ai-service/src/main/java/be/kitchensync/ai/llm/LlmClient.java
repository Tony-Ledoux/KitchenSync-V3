package be.kitchensync.ai.llm;

import be.kitchensync.ai.web.ApiException;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.client.HttpStatusCodeException;
import org.springframework.web.client.ResourceAccessException;
import org.springframework.web.client.RestClient;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

import java.time.Duration;
import java.util.ArrayList;
import java.util.List;

/**
 * Dunne client naar de OpenAI-compatibele provider (API.md §8):
 * {@code GET {base}/models} met {@code Authorization: Bearer <key>}.
 *
 * <p>Veiligheid (API.md §8): de API-key reist alleen in de
 * {@code Authorization}-header naar de provider en komt **nooit** in een
 * logregel of foutmelding — de uitzonderingen die deze klasse gooit
 * bevatten hooguit de (niet-geheime) base URL en de provider-message.
 */
@Component
public class LlmClient {

    private static final int MAX_PROVIDER_MESSAGE = 200;

    private final RestClient rest;
    private final ObjectMapper json;

    public LlmClient(@Value("${ai.request-timeout:PT2M}") Duration requestTimeout,
                     ObjectMapper json) {
        this.json = json;
        SimpleClientHttpRequestFactory factory = new SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(Duration.ofSeconds(10));
        factory.setReadTimeout(requestTimeout);
        this.rest = RestClient.builder().requestFactory(factory).build();
    }

    /**
     * Model-lijst van de provider. Provider-fouten (401/403/404/5xx) en
     * onbereikbaarheid worden vertaald naar {@code 502 LLM_UPSTREAM_ERROR}
     * met een Nederlandse, key-vrije melding (API.md §8).
     */
    public List<ModelDto> listModels(String baseUrl, String apiKey) {
        String base = normalizeBaseUrl(baseUrl);
        try {
            String body = rest.get()
                    .uri(base + "/models")
                    .header("Authorization", "Bearer " + apiKey)
                    .retrieve()
                    .body(String.class);
            return parseModels(body);
        } catch (HttpStatusCodeException ex) {
            throw new ApiException(502, "LLM_UPSTREAM_ERROR",
                    "De LLM-provider gaf een fout (" + providerMessage(ex) + "). "
                            + "Controleer de base URL en de API-key.");
        } catch (ResourceAccessException ex) {
            throw new ApiException(502, "LLM_UPSTREAM_ERROR",
                    "De LLM-provider is niet bereikbaar (" + base + "). "
                            + "Check de base URL en probeer het later opnieuw.");
        }
    }

    /**
     * Provider-antwoord {@code {"object":"list","data":[{id, owned_by?}]}} →
     * model-lijst. Onherkenbaar antwoord (bv. HTML-foutpagina) →
     * {@code 502 LLM_UPSTREAM_ERROR} met neutrale melding (géén body-lek).
     */
    private List<ModelDto> parseModels(String body) {
        if (body == null || body.isBlank()) {
            throw new ApiException(502, "LLM_UPSTREAM_ERROR",
                    "De provider gaf een leeg antwoord — probeer het later opnieuw.");
        }
        try {
            JsonNode root = json.readTree(body);
            JsonNode data = root.path("data");
            List<ModelDto> models = new ArrayList<>();
            if (data.isArray()) {
                for (JsonNode entry : data) {
                    String id = entry.path("id").asText("");
                    if (id.isBlank()) {
                        continue;
                    }
                    String ownedBy = entry.path("owned_by").isMissingNode()
                            ? null
                            : entry.path("owned_by").asText();
                    models.add(new ModelDto(id, ownedBy));
                }
            }
            return List.copyOf(models);
        } catch (ApiException e) {
            throw e;
        } catch (Exception e) {
            throw new ApiException(502, "LLM_UPSTREAM_ERROR",
                    "De provider gaf een onherkenbaar antwoord — probeer het later opnieuw.");
        }
    }

    /**
     * Provider-side foutmelding (OpenAI: {@code error.message}, Ollama:
     * {@code message}); afgekapt en sans-secrets. Fallback: de statuscode.
     */
    private String providerMessage(HttpStatusCodeException ex) {
        String body = ex.getResponseBodyAsString();
        if (body != null && !body.isBlank()) {
            try {
                JsonNode root = json.readTree(body);
                String message = root.path("error").path("message").asText("");
                if (message.isBlank()) {
                    message = root.path("message").asText("");
                }
                if (!message.isBlank()) {
                    return message.length() > MAX_PROVIDER_MESSAGE
                            ? message.substring(0, MAX_PROVIDER_MESSAGE) + "…"
                            : message;
                }
            } catch (Exception ignored) {
                // Niet-JSON (bv. HTML) → fallback onder.
            }
        }
        return "HTTP " + ex.getStatusCode().value();
    }

    private static String normalizeBaseUrl(String raw) {
        if (raw == null || raw.isBlank()) {
            throw new ApiException(400, "LLM_CONFIG_MISSING",
                    "De LLM-base URL ontbreekt — vul hem in bij de AI-instellingen van het huishouden.");
        }
        String base = raw.trim();
        if (!base.startsWith("http://") && !base.startsWith("https://")) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "De LLM-base URL moet met http:// of https:// beginnen "
                            + "(bijv. https://api.openai.com/v1).");
        }
        while (base.endsWith("/")) {
            base = base.substring(0, base.length() - 1);
        }
        return base;
    }
}
