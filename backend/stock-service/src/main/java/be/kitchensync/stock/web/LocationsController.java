package be.kitchensync.stock.web;

import be.kitchensync.stock.service.LocationService;
import be.kitchensync.stock.web.dto.CreateLocationRequest;
import be.kitchensync.stock.web.dto.LocationDto;
import be.kitchensync.stock.web.dto.PatchLocationRequest;
import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

/**
 * Opslaglocaties van het actieve huishouden (API.md §6).
 * Tenant-context komt uitsluitend uit de gateway-headers — de body
 * draagt geen {@code householdId} (AGENTS.md).
 */
@RestController
@RequestMapping("/stock/locations")
public class LocationsController {

    private final LocationService locationService;

    public LocationsController(LocationService locationService) {
        this.locationService = locationService;
    }

    @GetMapping
    public List<LocationDto> list(@RequestHeader("X-User-Id") String userId,
                                  @RequestHeader("X-Household-Id") String householdId) {
        return locationService.list(householdId);
    }

    @PostMapping
    public LocationDto create(@RequestHeader("X-User-Id") String userId,
                              @RequestHeader("X-Household-Id") String householdId,
                              @Valid @RequestBody CreateLocationRequest req) {
        return locationService.create(householdId, req);
    }

    @PatchMapping("/{id}")
    public LocationDto patch(@RequestHeader("X-User-Id") String userId,
                             @RequestHeader("X-Household-Id") String householdId,
                             @PathVariable String id,
                             @Valid @RequestBody PatchLocationRequest req) {
        return locationService.patch(householdId, id, req);
    }

    @DeleteMapping("/{id}")
    public ResponseEntity<Void> delete(@RequestHeader("X-User-Id") String userId,
                                       @RequestHeader("X-Household-Id") String householdId,
                                       @PathVariable String id) {
        locationService.delete(householdId, id);
        return ResponseEntity.noContent().build();
    }
}
