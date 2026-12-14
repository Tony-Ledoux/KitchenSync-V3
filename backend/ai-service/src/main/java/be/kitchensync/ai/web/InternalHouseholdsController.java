package be.kitchensync.ai.web;

import be.kitchensync.ai.service.AiSettingsService;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * Interne cascade-delete (API.md §3): auth-service roept dit aan bij
 * {@code DELETE /auth/households/{id}} — de AI-instelling van het
 * huishouden (incl. de opgeslagen, gecodeerde key) verdwijnt.
 *
 * <p>Alleen intern bereikbaar: de gateway routeert {@code /ai/**},
 * dus {@code /internal/**} komt nooit via de gateway binnen (zelfde
 * aanname als de overige services, API.md §3).
 */
@RestController
@RequestMapping("/internal/households")
public class InternalHouseholdsController {

    private final AiSettingsService service;

    public InternalHouseholdsController(AiSettingsService service) {
        this.service = service;
    }

    @DeleteMapping("/{householdId}")
    public ResponseEntity<Void> delete(@PathVariable String householdId,
                                       @RequestHeader("X-User-Id") String userId) {
        service.deleteHouseholdData(householdId);
        return ResponseEntity.noContent().build();
    }
}
