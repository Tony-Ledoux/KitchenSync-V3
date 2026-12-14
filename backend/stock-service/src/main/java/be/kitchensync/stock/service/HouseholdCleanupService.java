package be.kitchensync.stock.service;

import be.kitchensync.stock.repository.InventoryRepository;
import be.kitchensync.stock.repository.LocationRepository;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * Cascade-delete (API.md §3): {@code DELETE /auth/households/{id}} roept
 * intern {@code DELETE /stock/internal/households/{id}} aan
 * (auth-service's {@code HouseholdCascadeClient}).
 *
 * <p>Alleen bereikbaar op het interne netwerk — de gateway routeert
 * {@code /stock/**}, dus {@code /internal/**} is niet publiek bereikbaar.
 */
@Service
@Transactional
public class HouseholdCleanupService {

    private final InventoryRepository inventory;
    private final LocationRepository locations;

    public HouseholdCleanupService(InventoryRepository inventory, LocationRepository locations) {
        this.inventory = inventory;
        this.locations = locations;
    }

    public void deleteHouseholdData(String householdId) {
        inventory.deleteByHouseholdId(householdId);
        locations.deleteAllByHouseholdId(householdId);
    }
}
