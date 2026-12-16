package be.kitchensync.ai.llm;

import be.kitchensync.ai.web.ApiException;
import be.kitchensync.ai.web.RequestCancellation;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.node.ArrayNode;
import tools.jackson.databind.node.ObjectNode;

import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CancellationException;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.ExecutionException;

/**
 * Dunne client naar de OpenAI-compatibele provider (API.md §8):
 * {@code GET {base}/models} en {@code POST {base}/chat/completions}, beide
 * met {@code Authorization: Bearer <key>}.
 *
 * <p>Veiligheid (API.md §8): de API-key reist alleen in de
 * {@code Authorization}-header naar de provider en komt **nooit** in een
 * logregel of foutmelding — de uitzonderingen die deze klasse gooit
 * bevatten hooguit de (niet-geheime) base URL en de provider-message.
 *
 * <p>Transport: JDK {@link HttpClient} (i.p.v. RestClient) omdat de
 * chat-completion <b>annuleerbaar</b> moet zijn: {@code sendAsync} levert
 * een {@link CompletableFuture} die via {@code cancel(true)} de verbinding
 * naar de provider afbreekt. Zonder die afbraak zou de provider (en de
 * bijbehorende credits) doorgaan na een client-annulering — de
 * {@link RequestCancellation} die de controller op de client-abort zet,
 * hecht daar aan een handler.
 */
@Component
public class LlmClient {

    private static final int MAX_PROVIDER_MESSAGE = 200;

    private final HttpClient http;
    private final ObjectMapper json;
    private final int maxOutputTokens;
    private final Duration requestTimeout;

    public LlmClient(@Value("${ai.request-timeout:PT2M}") Duration requestTimeout,
                     @Value("${ai.max-output-tokens:4096}") int maxOutputTokens,
                     ObjectMapper json) {
        this.requestTimeout = requestTimeout;
        this.json = json;
        this.maxOutputTokens = maxOutputTokens;
        this.http = HttpClient.newBuilder()
                .connectTimeout(Duration.ofSeconds(10))
                .build();
    }

    /**
     * Eén chat-completion (API.md §8, v0.1.26): {@code POST {base}/chat/completions}
     * met system- + user-boodschap en {@code max_tokens} uit
     * {@code ai.max-output-tokens}. Retourneert de ruwe
     * {@code choices[0].message.content}-string (de service valideert die
     * zelf tegen het verwachte JSON-schema).
     *
     * <p><b>Annulering</b>: de returned future volgt de
     * {@code cancellation} — een {@link RequestCancellation#abort()}
     * annuleert de in-vlucht-provider-call ({@code cancel(true)} sluit de
     * socket; de provider ziet de afbraak en stopt). De future voltooit dan
     * exceptioneel met {@link CancellationException}: géén provider-fout,
     * dus géén {@code LLM_UPSTREAM_ERROR} — de caller weet dat de client
     * vertrokken is.
     *
     * <p>Provider-fouten worden vertaald naar {@code 502 LLM_UPSTREAM_ERROR}
     * (Nederlands, sans-key), net zoals bij {@code listModels}.
     */
    public CompletableFuture<String> chat(String baseUrl, String apiKey, String model,
                                          String systemMessage, String userMessage,
                                          RequestCancellation cancellation) {
        String base = normalizeBaseUrl(baseUrl);
        ObjectNode body = json.createObjectNode();
        if (model != null && !model.isBlank()) {
            body.put("model", model.trim());
        }
        body.put("temperature", 0.7);
        body.put("max_tokens", maxOutputTokens);
        ArrayNode messages = body.putArray("messages");
        ObjectNode system = messages.addObject();
        system.put("role", "system");
        system.put("content", systemMessage);
        ObjectNode user = messages.addObject();
        user.put("role", "user");
        user.put("content", userMessage);

        HttpRequest request = HttpRequest.newBuilder(URI.create(base + "/chat/completions"))
                .timeout(requestTimeout)
                .header("Authorization", "Bearer " + apiKey)
                .header("Content-Type", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString(body.toString(), StandardCharsets.UTF_8))
                .build();

        CompletableFuture<HttpResponse<String>> call =
                http.sendAsync(request, HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8));
        // Client-annulering => provider-call afbreken (socket sluit).
        cancellation.onAborted(() -> call.cancel(true));
        return call
                .thenApply(resp -> {
                    if (resp.statusCode() >= 400) {
                        throw new ApiException(502, "LLM_UPSTREAM_ERROR",
                                "De LLM-provider gaf een fout ("
                                        + providerMessage(resp.statusCode(), resp.body()) + "). "
                                        + "Controleer de base URL en de API-key.");
                    }
                    return parseChatResponse(resp.body());
                })
                .handle((content, ex) -> {
                    if (ex == null) {
                        return content;
                    }
                    Throwable t = root(ex);
                    if (t instanceof ApiException api) {
                        throw api;
                    }
                    if (t instanceof CancellationException cancel) {
                        throw cancel; // client vertrok: géén provider-fout
                    }
                    // HttpTimeoutException / HttpConnectTimeoutException /
                    // IOException (onbereikbaar, RST, …):
                    throw new ApiException(502, "LLM_UPSTREAM_ERROR",
                            "De LLM-provider is niet bereikbaar (" + base + "). "
                                    + "Check de base URL en probeer het later opnieuw.");
                });
    }

    /**
     * Model-lijst van de provider. Provider-fouten (401/403/404/5xx) en
     * onbereikbaarheid worden vertaald naar {@code 502 LLM_UPSTREAM_ERROR}
     * met een Nederlandse, key-vrije melding (API.md §8).
     *
     * <p>Deze call is kort en staat in géén lange requestflow, dus
     * blokkerend (geen annulering nodig).
     */
    public List<ModelDto> listModels(String baseUrl, String apiKey) {
        String base = normalizeBaseUrl(baseUrl);
        HttpRequest request = HttpRequest.newBuilder(URI.create(base + "/models"))
                .timeout(requestTimeout)
                .header("Authorization", "Bearer " + apiKey)
                .GET()
                .build();
        try {
            HttpResponse<String> resp =
                    http.send(request, HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8));
            if (resp.statusCode() >= 400) {
                throw new ApiException(502, "LLM_UPSTREAM_ERROR",
                        "De LLM-provider gaf een fout ("
                                + providerMessage(resp.statusCode(), resp.body()) + "). "
                                + "Controleer de base URL en de API-key.");
            }
            return parseModels(resp.body());
        } catch (IOException | InterruptedException e) {
            if (e instanceof InterruptedException ie) {
                Thread.currentThread().interrupt();
            }
            throw new ApiException(502, "LLM_UPSTREAM_ERROR",
                    "De LLM-provider is niet bereikbaar (" + base + "). "
                            + "Check de base URL en probeer het later opnieuw.");
        }
    }

    /**
     * Provider-antwoord {@code {"choices":[{"message":{"content":"…"}}]}} →
     * de content-string. Ontbrekende/lege content →
     * {@code 502 LLM_UPSTREAM_ERROR} (neutrale melding, géén body-lek).
     */
    private String parseChatResponse(String body) {
        if (body == null || body.isBlank()) {
            throw new ApiException(502, "LLM_UPSTREAM_ERROR",
                    "De provider gaf een leeg antwoord — probeer het later opnieuw.");
        }
        try {
            JsonNode root = json.readTree(body);
            String content = root.path("choices").path(0).path("message").path("content").asString("");
            if (content.isBlank()) {
                throw new ApiException(502, "LLM_UPSTREAM_ERROR",
                        "De provider gaf een onherkenbaar antwoord — probeer het later opnieuw.");
            }
            return content;
        } catch (ApiException e) {
            throw e;
        } catch (Exception e) {
            throw new ApiException(502, "LLM_UPSTREAM_ERROR",
                    "De provider gaf een onherkenbaar antwoord — probeer het later opnieuw.");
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
                    String id = entry.path("id").asString("");
                    if (id.isBlank()) {
                        continue;
                    }
                    String ownedBy = entry.path("owned_by").isMissingNode()
                            ? null
                            : entry.path("owned_by").asString();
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
    private String providerMessage(int statusCode, String body) {
        if (body != null && !body.isBlank()) {
            try {
                JsonNode root = json.readTree(body);
                String message = root.path("error").path("message").asString("");
                if (message.isBlank()) {
                    message = root.path("message").asString("");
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
        return "HTTP " + statusCode;
    }

    /** De oorspronkelijke exceptie, uitgepakt onder een
     * {@link CompletionException}/{@link ExecutionException}-wrapper. */
    private static Throwable root(Throwable t) {
        while ((t instanceof CompletionException || t instanceof ExecutionException)
                && t.getCause() != null) {
            t = t.getCause();
        }
        return t;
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
