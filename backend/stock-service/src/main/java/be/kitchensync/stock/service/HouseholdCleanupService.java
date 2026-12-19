package be.kitchensync.stock.service;

import be.kitchensync.stock.repository.DiscardLogRepository;
import be.kitchensync.stock.repository.InventoryRepository;
import be.kitchensync.stock.repository.LocationRepository;
import lombok.RequiredArgsConstructor;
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
@RequiredArgsConstructor
@Transactional
public class HouseholdCleanupService {

    private final InventoryRepository inventory;
    private final LocationRepository locations;
    private final DiscardLogRepository discardLogs;


    public void deleteHouseholdData(String householdId) {
        inventory.deleteByHouseholdId(householdId);
        locations.deleteAllByHouseholdId(householdId);
        discardLogs.deleteByHouseholdId(householdId);
    }
}
