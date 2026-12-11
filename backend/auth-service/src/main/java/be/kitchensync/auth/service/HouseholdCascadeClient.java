package be.kitchensync.auth.service;

import be.kitchensync.auth.config.CascadeProperties;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;

import java.util.List;

/**
 * Cascade-delete (API.md §3): {@code DELETE /auth/households/{id}} roept per
 * zusterservice {@code DELETE {base-url}/internal/households/{id}} aan.
 *
 * <p>Best-effort: een onbereikbare service mag het huishouden in auth-service
 * niet blokkeren — falen wordt gelogd, de data van de overige services wordt
 * later opgeruimd door hun eigen GC (API.md §4: "foto's blijven in storage tot GC").
 */
@Component
public class HouseholdCascadeClient {

    private static final Logger log = LoggerFactory.getLogger(HouseholdCascadeClient.class);

    private final List<String> baseUrls;
    private final RestClient rest = RestClient.create();

    public HouseholdCascadeClient(CascadeProperties properties) {
        this.baseUrls = properties.baseUrls();
    }

    public void notifyHouseholdDeleted(String householdId, String userId) {
        for (String baseUrl : baseUrls) {
            try {
                rest.delete()
                        .uri(baseUrl + "/internal/households/{id}", householdId)
                        .header("X-User-Id", userId)
                        .retrieve()
                        .toBodilessEntity();
            } catch (Exception e) {
                log.warn("Cascade-delete voor huishouden {} bij {} mislukt: {}",
                        householdId, baseUrl, e.getMessage());
            }
        }
    }
}
