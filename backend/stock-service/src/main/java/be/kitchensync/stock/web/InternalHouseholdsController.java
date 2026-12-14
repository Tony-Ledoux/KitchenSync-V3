package be.kitchensync.stock.web;

import be.kitchensync.stock.service.HouseholdCleanupService;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * Interne cascade-delete (API.md §3): auth-service roept dit aan bij
 * {@code DELETE /auth/households/{id}} — alle stock-data van het
 * huishouden verdwijnt.
 *
 * <p>Alleen intern bereikbaar: de gateway routeert {@code /stock/**},
 * dus {@code /internal/**} komt nooit via de gateway binnen.
 */
@RestController
@RequestMapping("/internal/households")
public class InternalHouseholdsController {

    private final HouseholdCleanupService cleanup;

    public InternalHouseholdsController(HouseholdCleanupService cleanup) {
        this.cleanup = cleanup;
    }

    @DeleteMapping("/{householdId}")
    public ResponseEntity<Void> delete(@PathVariable String householdId,
                                       @RequestHeader("X-User-Id") String userId) {
        cleanup.deleteHouseholdData(householdId);
        return ResponseEntity.noContent().build();
    }
}
