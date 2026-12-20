package be.kitchensync.gateway.web;

import org.springframework.core.io.buffer.DataBuffer;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.server.reactive.ServerHttpResponse;
import org.springframework.web.server.ServerWebExchange;
import reactor.core.publisher.Mono;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.json.JsonMapper;

import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * Schrijft fout-responses in het contract-formaat van {@code docs/API.md §1.1}
 * ({@code {code, message}}) — de gateway antwoordt zelf met dezelfde
 * code's als de services.
 */
public final class WebErrors {

    // Jackson 3 (tools.jackson): ObjectMapper is een interface —
    // JsonMapper is de concrete implementatie.
    private static final ObjectMapper MAPPER = new JsonMapper();

    private WebErrors() {
    }

    public static Mono<Void> write(ServerWebExchange exchange, int status, String code, String message) {
        return write(exchange, status, code, message, null);
    }

    /** @param retryAfterSeconds voor de {@code Retry-After}-header (429). */
    public static Mono<Void> write(ServerWebExchange exchange, int status, String code,
                                   String message, Long retryAfterSeconds) {
        ServerHttpResponse response = exchange.getResponse();
        if (response.isCommitted()) {
            return Mono.error(
                    new IllegalStateException("Response al verzonden — fout niet meer schrijfbaar."));
        }
        response.setStatusCode(HttpStatus.valueOf(status));
        response.getHeaders().setContentType(MediaType.APPLICATION_JSON);
        if (retryAfterSeconds != null) {
            response.getHeaders().set("Retry-After", String.valueOf(retryAfterSeconds));
        }
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("code", code);
        body.put("message", message);
        byte[] bytes;
        try {
            bytes = MAPPER.writeValueAsBytes(body);
        } catch (Exception e) {
            bytes = "{\"code\":\"INTERNAL\",\"message\":\"Er ging iets onverwachts mis.\"}".getBytes(StandardCharsets.UTF_8);
        }
        DataBuffer buffer = response.bufferFactory().wrap(bytes);
        return response.writeWith(Mono.just(buffer));
    }
}
