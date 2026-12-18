package be.kitchensync.planning.client;

import be.kitchensync.planning.web.ApiException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;
import org.springframework.web.client.ResourceAccessException;
import org.springframework.web.client.RestClient;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

import java.time.Duration;
import java.util.ArrayList;
import java.util.List;

/**
 * Voorraad ophalen uit de stock-service (API.md §6) voor de
 * missing-items-berekening (API.md §5, v0.1.34).
 *
 * <p>Tenancy: tenant-headers ({@code X-User-Id}/{@code X-Household-Id})
 * worden doorgegeven; de stock-service filtert zelf op het huishouden.
 *
 * <p>De stock-service is hier <b>optioneel</b>: onbereikbaar mag géén
 * {@code 500} worden, maar een {@code unavailable}-signaal zodat de
 * app een hint toont in plaats van "niets ontbreekt". Daardoor gooit
 * deze client géén exceptions; hij levert een leeg overzicht op falen.
 */
@Component
public class StockClient {

    private static final Logger log = LoggerFactory.getLogger(StockClient.class);

    /** Eén voorraaditem zoals de missing-items-berekening het nodig heeft. */
    public record StockItem(
            String productId,
            String unit,
            double quantity
    ) {
    }

    /**
     * Resultaat van de voorraad-opvraging: de items én een vlag of de
     * stock-service bereikbaar was. {@code available = false} → de
     * caller toont "onbereikbaar" (502-equivalent) i.p.v. "geen tekorten".
     */
    public record StockResult(List<StockItem> items, boolean available) {
    }

    private final RestClient rest;
    private final ObjectMapper json;
    private final String stockBaseUrl;

    public StockClient(
            @Value("${planning.stock.base-url}") String stockBaseUrl,
            ObjectMapper json) {
        this.stockBaseUrl = trimTrailingSlash(stockBaseUrl);
        this.json = json;
        org.springframework.http.client.SimpleClientHttpRequestFactory factory =
                new org.springframework.http.client.SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(Duration.ofSeconds(5));
        factory.setReadTimeout(Duration.ofSeconds(15));
        this.rest = RestClient.builder().requestFactory(factory).build();
    }

    /**
     * Alle voorraad-items van het huishouden (ook Inname), vlak
     * ontpakt als {@code (productId, unit, quantity)}. Op falen →
     * {@code available = false} + lege lijst (niet 500).
     */
    public StockResult inventory(String userId, String householdId) {
        try {
            String body = rest.get().uri(stockBaseUrl + "/stock/inventory")
                    .header("X-User-Id", userId)
                    .header("X-Household-Id", householdId)
                    .retrieve()
                    .body(String.class);
            if (body == null || body.isBlank()) {
                return new StockResult(List.of(), false);
            }
            JsonNode array = json.readTree(body);
            List<StockItem> out = new ArrayList<>();
            if (array.isArray()) {
                for (JsonNode n : array) {
                    String productId = n.path("productId").asString(null);
                    String unit = n.path("unit").asString(null);
                    double quantity = n.path("quantity").asDouble(0);
                    if (quantity <= 0) {
                        continue;
                    }
                    out.add(new StockItem(productId, unit, quantity));
                }
            }
            return new StockResult(List.copyOf(out), true);
        } catch (ApiException e) {
            // 404/andere contractfout: niet bereikbaar als "voorraad" voor dit doel.
            log.warn("Voorraad-opvraging faalde: {}", e.getMessage());
            return new StockResult(List.of(), false);
        } catch (org.springframework.web.client.RestClientResponseException e) {
            log.warn("Voorraad-opvraging gaf HTTP {}: {}", e.getStatusCode().value(), e.getMessage());
            return new StockResult(List.of(), false);
        } catch (ResourceAccessException e) {
            log.warn("Voorraad-service onbereikbaar: {}", e.getMessage());
            return new StockResult(List.of(), false);
        } catch (Exception e) {
            log.warn("Voorraad-opvraging onherkenbaar: {}", e.getMessage());
            return new StockResult(List.of(), false);
        }
    }

    private static String trimTrailingSlash(String s) {
        if (s == null) {
            return "";
        }
        String t = s.trim();
        while (t.endsWith("/")) {
            t = t.substring(0, t.length() - 1);
        }
        return t;
    }
}
