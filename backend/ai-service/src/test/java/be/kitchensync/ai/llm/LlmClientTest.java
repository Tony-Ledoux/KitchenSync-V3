package be.kitchensync.ai.llm;

import be.kitchensync.ai.web.ApiException;
import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import tools.jackson.databind.json.JsonMapper;

import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ConcurrentMap;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/**
 * Unit-tests voor de provider-proxy (API.md §8): parsen van de
 * {@code /models}-response, foutvertaling naar
 * {@code 502 LLM_UPSTREAM_ERROR} (Nederlands, sans-key) en de
 * {@code Authorization: Bearer <key>}-header.
 */
class LlmClientTest {

    private HttpServer provider;
    private int port;
    private LlmClient client;

    private final ConcurrentMap<String, String> lastHeaders = new ConcurrentHashMap<>();

    @BeforeEach
    void startProvider() throws IOException {
        provider = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        provider.start();
        port = provider.getAddress().getPort();
        client = new LlmClient(Duration.ofSeconds(5), 4096, new JsonMapper());
    }

    @AfterEach
    void stopProvider() {
        provider.stop(0);
    }

    private void route(String path, int status, String body) {
        provider.createContext(path, exchange -> {
            lastHeaders.put("authorization", exchange.getRequestHeaders().getFirst("Authorization"));
            byte[] out = body.getBytes(StandardCharsets.UTF_8);
            exchange.getResponseHeaders().add("Content-Type", "application/json");
            exchange.sendResponseHeaders(status, out.length);
            try (OutputStream os = exchange.getResponseBody()) {
                os.write(out);
            }
        });
    }

    private String base() {
        return "http://127.0.0.1:" + port;
    }

    // ── succespad ─────────────────────────────────────────────────────

    @Test
    void parsesOpenAiShapedModelsResponse() {
        route("/models", 200, """
                {"object":"list","data":[
                  {"id":"gpt-4o","owned_by":"openai"},
                  {"id":"gpt-4o-mini"},
                  {"id":""}
                ]}
                """);

        List<ModelDto> models = client.listModels(base(), "sk-test");

        assertThat(models).containsExactly(
                new ModelDto("gpt-4o", "openai"),
                new ModelDto("gpt-4o-mini", null));
    }

    @Test
    void sendsBearerKeyOnlyInAuthorizationHeader() {
        route("/models", 200, """
                {"data":[{"id":"m-1"}]}
                """);

        client.listModels(base(), "sk-supergeheim");

        assertThat(lastHeaders.get("authorization")).isEqualTo("Bearer sk-supergeheim");
    }

    @Test
    void trimsTrailingSlashesFromBaseUrl() {
        route("/models", 200, """
                {"data":[{"id":"m-1"}]}
                """);

        List<ModelDto> models = client.listModels(base() + "//", "sk-test");

        assertThat(models).hasSize(1);
    }

    // ── provider-fouten → 502 LLM_UPSTREAM_ERROR ──────────────────────

    @Test
    void provider401BecomesUpstreamErrorWithProviderMessage() {
        route("/models", 401, """
                {"error":{"message":"Invalid API key"}}
                """);

        assertThatThrownBy(() -> client.listModels(base(), "sk-wrong"))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> {
                    ApiException api = (ApiException) ex;
                    assertThat(api.getStatus()).isEqualTo(502);
                    assertThat(api.getCode()).isEqualTo("LLM_UPSTREAM_ERROR");
                    assertThat(api.getMessage()).contains("Invalid API key");
                    assertThat(api.getMessage()).doesNotContain("sk-wrong");
                });
    }

    @Test
    void unreachableProviderBecomesUpstreamError() {
        // Provider draait, maar de route bestaat niet → 404 van de
        // fake-server; voor de onbereikbare-provider-case sluiten we een
        // aparte poort.
        int deadPort = freePort();
        assertThatThrownBy(() ->
                client.listModels("http://127.0.0.1:" + deadPort, "sk-test"))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> {
                    ApiException api = (ApiException) ex;
                    assertThat(api.getStatus()).isEqualTo(502);
                    assertThat(api.getCode()).isEqualTo("LLM_UPSTREAM_ERROR");
                    assertThat(api.getMessage()).contains("127.0.0.1:" + deadPort);
                    assertThat(api.getMessage()).doesNotContain("sk-test");
                });
    }

    @Test
    void htmlErrorPageBecomesNeutralUpstreamError() {
        route("/models", 502, "<html><body><h1>Bad Gateway</h1></body></html>");

        assertThatThrownBy(() -> client.listModels(base(), "sk-test"))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> {
                    ApiException api = (ApiException) ex;
                    assertThat(api.getStatus()).isEqualTo(502);
                    assertThat(api.getCode()).isEqualTo("LLM_UPSTREAM_ERROR");
                    assertThat(api.getMessage()).doesNotContain("Bad Gateway");
                });
    }

    @Test
    void emptyResponseBecomesUpstreamError() {
        provider.createContext("/models", exchange ->
                exchange.sendResponseHeaders(200, -1));

        assertThatThrownBy(() -> client.listModels(base(), "sk-test"))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> {
                    ApiException api = (ApiException) ex;
                    assertThat(api.getStatus()).isEqualTo(502);
                    assertThat(api.getCode()).isEqualTo("LLM_UPSTREAM_ERROR");
                });
    }

    // ── client-side validatie (nog vóór de netwerkcall) ───────────────

    @Test
    void missingBaseUrlIsConfigMissing() {
        assertThatThrownBy(() -> client.listModels("   ", "sk-test"))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> {
                    ApiException api = (ApiException) ex;
                    assertThat(api.getStatus()).isEqualTo(400);
                    assertThat(api.getCode()).isEqualTo("LLM_CONFIG_MISSING");
                });
    }

    @Test
    void baseUrlWithoutSchemeIsValidationError() {
        assertThatThrownBy(() -> client.listModels("api.openai.com/v1", "sk-test"))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> {
                    ApiException api = (ApiException) ex;
                    assertThat(api.getStatus()).isEqualTo(400);
                    assertThat(api.getCode()).isEqualTo("VALIDATION_ERROR");
                });
    }

    private static int freePort() {
        try (java.net.ServerSocket socket = new java.net.ServerSocket(0)) {
            return socket.getLocalPort();
        } catch (IOException e) {
            throw new AssertionError(e);
        }
    }
}
