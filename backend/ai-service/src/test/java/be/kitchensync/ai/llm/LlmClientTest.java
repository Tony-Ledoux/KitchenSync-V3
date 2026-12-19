package be.kitchensync.ai.llm;

import be.kitchensync.ai.web.ApiException;
import be.kitchensync.ai.web.RequestCancellation;
import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import tools.jackson.databind.json.JsonMapper;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.CancellationException;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ConcurrentMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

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

    // ── chat-completions ────────────────────────────────────────────────

    @Test
    void chatReturnsAssistantContent() throws Exception {
        // NB: de content is zelf een JSON-document — binnen de text block
        // moet een dubbel aanhalingstekens dus \\" zijn (→ \" in de JSON).
        route("/chat/completions", 200, """
                {"choices":[{"message":{"role":"assistant","content":"{\\"name\\":\\"Test\\"}"}}]}
                """);

        String content = client.chat(base(), "sk-test", "gpt-4o", "systeem", "gebruiker",
                new RequestCancellation())
                .get(5, TimeUnit.SECONDS);

        assertThat(content).isEqualTo("{\"name\":\"Test\"}");
    }

    @Test
    void chatSendsModelTemperatureMaxTokensAndMessages() throws Exception {
        String captured = captureRequestBody("sys", "usr");

        tools.jackson.databind.JsonNode root =
                new JsonMapper().readTree(captured);
        assertThat(root.path("model").asString()).isEqualTo("gpt-4o");
        assertThat(root.path("temperature").asDouble()).isEqualTo(0.7);
        assertThat(root.path("max_tokens").asInt()).isEqualTo(4096);
        assertThat(root.path("messages").size()).isEqualTo(2);
        assertThat(root.path("messages").get(0).path("role").asString()).isEqualTo("system");
        assertThat(root.path("messages").get(0).path("content").asString()).isEqualTo("sys");
        assertThat(root.path("messages").get(1).path("role").asString()).isEqualTo("user");
        assertThat(root.path("messages").get(1).path("content").asString()).isEqualTo("usr");
    }

    @Test
    void chatProvider401BecomesUpstreamErrorWithProviderMessage() {
        route("/chat/completions", 401, """
                {"error":{"message":"Invalid API key"}}
                """);

        CompletableFuture<String> chat = client.chat(base(), "sk-wrong", null, "s", "u",
                new RequestCancellation());

        assertThatThrownBy(() -> chat.get(5, TimeUnit.SECONDS))
                .isInstanceOfSatisfying(ExecutionException.class, ex -> {
                    ApiException api = (ApiException) root(ex.getCause());
                    assertThat(api.getStatus()).isEqualTo(502);
                    assertThat(api.getCode()).isEqualTo("LLM_UPSTREAM_ERROR");
                    assertThat(api.getMessage()).contains("Invalid API key");
                    assertThat(api.getMessage()).doesNotContain("sk-wrong");
                });
    }

    @Test
    void chatTimeoutBecomesUpstreamError() throws Exception {
        // Raw-socket "provider" die de request leest maar **nooit** antwoordt.
        try (ServerSocket server = new ServerSocket(0)) {
            Thread slow = new Thread(() -> {
                try (Socket s = server.accept()) {
                    s.setSoTimeout(30_000);
                    InputStream in = s.getInputStream();
                    while (in.read() != -1) {
                        // alles leeglezen (headers + body); daarna stil.
                    }
                } catch (Exception ignored) {
                }
            }, "slow-provider");
            slow.setDaemon(true);
            slow.start();

            LlmClient fastClient = new LlmClient(Duration.ofSeconds(2), 4096, new JsonMapper());
            Throwable error = null;
            try {
                fastClient.chat("http://127.0.0.1:" + server.getLocalPort(), "sk-test", null, "s", "u",
                        new RequestCancellation()).get(10, TimeUnit.SECONDS);
            } catch (Throwable e) {
                error = e;
            }

            ApiException api = (ApiException) root(error);
            assertThat(api.getStatus()).isEqualTo(502);
            assertThat(api.getCode()).isEqualTo("LLM_UPSTREAM_ERROR");
            assertThat(api.getMessage()).contains("niet bereikbaar");
        }
    }

    @Test
    void cancelledChatAbortsTheProviderConnection() throws Exception {
        // Raw-socket "provider": leest de request, signaleert "started" en
        // blokkeert daarna op een socket-read (zoals een LLM die berekent).
        // Een client-abort = EOF/SocketException op die read.
        try (ServerSocket server = new ServerSocket(0)) {
            CountDownLatch started = new CountDownLatch(1);
            CountDownLatch finished = new CountDownLatch(1);
            AtomicBoolean abortSeen = new AtomicBoolean(false);
            AtomicReference<String> note = new AtomicReference<>("onbekend");

            Thread provider = new Thread(() -> {
                try (Socket s = server.accept()) {
                    s.setSoTimeout(30_000);
                    InputStream in = s.getInputStream();
                    StringBuilder hdr = new StringBuilder();
                    int c;
                    while ((c = in.read()) != -1) {
                        hdr.append((char) c);
                        if (hdr.length() >= 4 && hdr.substring(hdr.length() - 4).equals("\r\n\r\n")) {
                            break;
                        }
                    }
                    int contentLength = 0;
                    for (String line : hdr.toString().split("\r\n")) {
                        if (line.toLowerCase().startsWith("content-length:")) {
                            contentLength = Integer.parseInt(line.substring(15).trim());
                        }
                    }
                    byte[] body = new byte[contentLength];
                    int off = 0;
                    while (off < contentLength) {
                        int n = in.read(body, off, contentLength - off);
                        if (n < 0) {
                            abortSeen.set(true);
                            note.set("EOF tijdens request-lezen");
                            return;
                        }
                        off += n;
                    }
                    started.countDown();
                    int b = in.read(); // blokkerend: tot de client stopt of 30s
                    if (b == -1) {
                        abortSeen.set(true);
                        note.set("EOF (client sloot de verbinding)");
                    } else {
                        note.set("ongeveer data(" + b + ") ontvangen");
                    }
                } catch (Exception e) {
                    abortSeen.set(true);
                    note.set("exception: " + e.getClass().getSimpleName() + ": " + e.getMessage());
                } finally {
                    finished.countDown();
                }
            }, "fake-llm");
            provider.setDaemon(true);
            provider.start();

            RequestCancellation cancellation = new RequestCancellation();
            CompletableFuture<String> chat = client.chat(
                    "http://127.0.0.1:" + server.getLocalPort(), "sk-test", null, "s", "u",
                    cancellation);

            assertThat(started.await(5, TimeUnit.SECONDS))
                    .as("provider heeft de request ontvangen").isTrue();
            Thread.sleep(200); // de "LLM" krijgt even de tijd om te "berekenen"
            cancellation.abort();

            assertThat(finished.await(5, TimeUnit.SECONDS))
                    .as("provider zag de afbraak binnen 5s (note: " + note.get() + ")")
                    .isTrue();
            assertThat(abortSeen).as("note: " + note.get()).isTrue();

            // De chat-future voltooit met CancellationException (géén provider-fout).
            Throwable error = null;
            try {
                chat.get(5, TimeUnit.SECONDS);
            } catch (Throwable e) {
                error = e;
            }
            assertThat(root(error)).as("annulering, géén LLM_UPSTREAM_ERROR")
                    .isInstanceOf(CancellationException.class);
        }
    }

    /**
     * Stelt de {@code /chat/completions}-route in, stuurt één chat-request
     * en levert de ontvangen request-body terug voor inspectie.
     */
    private String captureRequestBody(String systemMessage, String userMessage) throws Exception {
        final String[] captured = {null};
        provider.createContext("/chat/completions", exchange -> {
            captured[0] = new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8);
            byte[] out = """
                    {"choices":[{"message":{"content":"ok"}}]}
                    """.getBytes(StandardCharsets.UTF_8);
            exchange.getResponseHeaders().add("Content-Type", "application/json");
            exchange.sendResponseHeaders(200, out.length);
            try (OutputStream os = exchange.getResponseBody()) {
                os.write(out);
            }
        });
        client.chat(base(), "sk-test", "gpt-4o", systemMessage, userMessage,
                new RequestCancellation()).get(5, TimeUnit.SECONDS);
        return captured[0];
    }

    private static Throwable root(Throwable t) {
        while ((t instanceof CompletionException || t instanceof ExecutionException)
                && t.getCause() != null) {
            t = t.getCause();
        }
        return t;
    }

    private static int freePort() {
        try (java.net.ServerSocket socket = new java.net.ServerSocket(0)) {
            return socket.getLocalPort();
        } catch (IOException e) {
            throw new AssertionError(e);
        }
    }
}
