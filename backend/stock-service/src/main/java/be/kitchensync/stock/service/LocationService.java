package be.kitchensync.stock.service;

import be.kitchensync.stock.domain.StorageLocation;
import be.kitchensync.stock.repository.InventoryRepository;
import be.kitchensync.stock.repository.LocationRepository;
import be.kitchensync.stock.web.ApiException;
import be.kitchensync.stock.web.dto.CreateLocationRequest;
import be.kitchensync.stock.web.dto.LocationDto;
import be.kitchensync.stock.web.dto.PatchLocationRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.UUID;

/**
 * Opslaglocaties (API.md §6). Alle operaties zijn per tenant:
 * {@code householdId} komt uit de gateway-header {@code X-Household-Id}
 * en wordt hier expliciet overal mee meegegeven. Buiten-jouw-tenant =
 * 404 (anti-lek, API.md §1.1).
 */
@Service
@Transactional
public class LocationService {

    private final LocationRepository locations;
    private final InventoryRepository inventory;

    public LocationService(LocationRepository locations, InventoryRepository inventory) {
        this.locations = locations;
        this.inventory = inventory;
    }

    public List<LocationDto> list(String householdId) {
        // Groeperen op ruimte, daarna op naam — apparaten per ruimte bij elkaar.
        return locations.findByHouseholdIdOrderByPhysicalLocationAscNameAsc(householdId).stream()
                .map(LocationDto::from)
                .toList();
    }

    public LocationDto create(String householdId, CreateLocationRequest req) {
        String name = req.name().trim();
        String physicalLocation = req.physicalLocation().trim();
        requireNameUniqueInHousehold(householdId, name, physicalLocation, null);
        StorageLocation location = new StorageLocation(
                UUID.randomUUID().toString(), householdId, req.type(), name, physicalLocation);
        return LocationDto.from(locations.save(location));
    }

    public LocationDto patch(String householdId, String id, PatchLocationRequest req) {
        StorageLocation location = find(householdId, id);
        if (req.name() != null && !req.name().isBlank()) {
            location.setName(req.name().trim());
        }
        if (req.physicalLocation() != null && !req.physicalLocation().isBlank()) {
            location.setPhysicalLocation(req.physicalLocation().trim());
        }
        if (req.type() != null) {
            location.setType(req.type());
        }
        // Naam én/of ruimte gewijzigd → unieke-identiteit opnieuw toetsen
        // (het item zelf mag niet meetellen).
        requireNameUniqueInHousehold(householdId, location.getName(),
                location.getPhysicalLocation(), location.getId());
        return LocationDto.from(location);
    }

    /**
     * Verwijderen — alleen als de locatie leeg is, anders
     * {@code 409 CONFLICT} (API.md §6).
     */
    public void delete(String householdId, String id) {
        StorageLocation location = find(householdId, id);
        if (inventory.existsByHouseholdIdAndLocationId(householdId, id)) {
            throw new ApiException(409, "CONFLICT",
                    "Deze locatie bevat nog voorraad. Verplaats of verwijder eerst de items.");
        }
        locations.delete(location);
    }

    /**
     * Unieke identiteit (v0.1.19): dezelfde <b>naam</b> in dezelfde <b>fysieke
     * locatie</b> mag per huishouden maar één keer (case-insensitief) →
     * anders {@code 409 CONFLICT}. De naam mag wél in een andere ruimte
     * herhaald worden. {@code excludeId} = het item dat zelf wordt gewijzigd
     * (bij {@code PATCH}) — tellen we niet mee; {@code null} bij {@code POST}.
     */
    private void requireNameUniqueInHousehold(String householdId, String name,
                                              String physicalLocation, String excludeId) {
        boolean exists = excludeId == null
                ? locations.existsByHouseholdIdAndNameIgnoreCaseAndPhysicalLocationIgnoreCase(
                        householdId, name, physicalLocation)
                : locations.existsByHouseholdIdAndNameIgnoreCaseAndPhysicalLocationIgnoreCaseAndIdNot(
                        householdId, name, physicalLocation, excludeId);
        if (exists) {
            throw new ApiException(409, "CONFLICT",
                    "Er staat al een '" + name + "' in '" + physicalLocation + "'. "
                            + "Geef het toestel een andere naam of kies een andere ruimte.");
        }
    }

    /** Buiten-jouw-huishouden = 404 (lekt niet dat de locatie bestaat). */
    private StorageLocation find(String householdId, String id) {
        return locations.findById(id)
                .filter(l -> l.getHouseholdId().equals(householdId))
                .orElseThrow(() -> notFound());
    }

    static ApiException notFound() {
        return new ApiException(404, "RESOURCE_NOT_FOUND", "Er is geen opslaglocatie met deze id.");
    }
}
