package be.kitchensync.stock.repository;

import be.kitchensync.stock.domain.DiscardLog;
import org.springframework.data.jpa.repository.JpaRepository;

import java.time.Instant;
import java.util.List;

/**
 * Discard-logs (v0.1.35). Alle queries zijn per tenant: de service voert
 * {@code householdId} (uit de gateway-header) zelf door.
 */
public interface DiscardLogRepository extends JpaRepository<DiscardLog, String> {

    /** Alle logs van het huishouden na [after] (nieuwste venster-first). */
    List<DiscardLog> findByHouseholdIdAndDiscardedAtAfter(String householdId, Instant after);

    /** Cascade-delete bij {@code DELETE /auth/households/{id}} (API.md §3). */
    void deleteByHouseholdId(String householdId);
}
