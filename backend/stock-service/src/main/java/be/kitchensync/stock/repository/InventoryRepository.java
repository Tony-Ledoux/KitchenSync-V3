package be.kitchensync.stock.repository;

import be.kitchensync.stock.domain.InventoryItem;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;

/**
 * Voorraaditems. Alle queries zijn per tenant: de service voert
 * {@code householdId} (uit de gateway-header) zelf door.
 */
public interface InventoryRepository extends JpaRepository<InventoryItem, String> {

    List<InventoryItem> findByHouseholdId(String householdId);

    boolean existsByIdAndHouseholdId(String id, String householdId);

    /** Een locatie is alleen verwijderbaar als dit leeg is (API.md §6: anders 409). */
    boolean existsByHouseholdIdAndLocationId(String householdId, String locationId);

    void deleteByHouseholdId(String householdId);
}
