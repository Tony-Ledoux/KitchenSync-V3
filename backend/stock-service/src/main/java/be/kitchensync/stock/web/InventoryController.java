package be.kitchensync.stock.web;

import be.kitchensync.stock.service.InventoryService;
import be.kitchensync.stock.web.dto.ConsumeRequest;
import be.kitchensync.stock.web.dto.CreateItemRequest;
import be.kitchensync.stock.web.dto.DiscardStatsDto;
import be.kitchensync.stock.web.dto.ItemDto;
import be.kitchensync.stock.web.dto.PatchItemRequest;
import be.kitchensync.stock.web.dto.SplitRequest;
import lombok.RequiredArgsConstructor;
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
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

/**
 * Voorraad van het actieve huishouden (API.md §6).
 *
 * <p>Staging (v0.1.18): zonder {@code locationId} ligt een item in de
 * Inname; {@code ?staged=true} filtert die, {@code PATCH} met
 * {@code staged: true} brengt een item er terug.
 */
@RestController
@RequiredArgsConstructor
@RequestMapping("/stock/inventory")
public class InventoryController {

    private final InventoryService inventoryService;


    @GetMapping
    public List<ItemDto> list(@RequestHeader("X-User-Id") String userId,
                              @RequestHeader("X-Household-Id") String householdId,
                              @RequestParam(required = false) String locationId,
                              @RequestParam(required = false) Boolean staged,
                              @RequestParam(required = false) Integer expiringWithin,
                              @RequestParam(required = false) String search) {
        return inventoryService.list(householdId, locationId, staged, expiringWithin, search);
    }

    /** Spoedig verlopend voor het Home-dashboard (API.md §6). */
    @GetMapping("/expiring")
    public List<ItemDto> expiring(@RequestHeader("X-User-Id") String userId,
                                  @RequestHeader("X-Household-Id") String householdId,
                                  @RequestParam(defaultValue = "${stock.expiry-warning-days:7}") int days) {
        return inventoryService.expiring(householdId, days);
    }

    /**
     * Cumulatieve tellers weggegooid & verlopen voor het Home-dashboard
     * (v0.1.35): laatste 7 / 30 / 365 dagen, per venster
     * {@code EXPIRED} vs. {@code DISCARDED}.
     */
    @GetMapping("/discard-stats")
    public DiscardStatsDto discardStats(@RequestHeader("X-User-Id") String userId,
                                        @RequestHeader("X-Household-Id") String householdId) {
        return inventoryService.discardStats(householdId);
    }

    @PostMapping
    public ItemDto create(@RequestHeader("X-User-Id") String userId,
                          @RequestHeader("X-Household-Id") String householdId,
                          @Valid @RequestBody CreateItemRequest req) {
        return inventoryService.create(householdId, req);
    }

    @PatchMapping("/{id}")
    public ItemDto patch(@RequestHeader("X-User-Id") String userId,
                         @RequestHeader("X-Household-Id") String householdId,
                         @PathVariable String id,
                         @Valid @RequestBody PatchItemRequest req) {
        return inventoryService.patch(householdId, id, req);
    }

    @DeleteMapping("/{id}")
    public ResponseEntity<Void> delete(@RequestHeader("X-User-Id") String userId,
                                       @RequestHeader("X-Household-Id") String householdId,
                                       @PathVariable String id) {
        inventoryService.delete(householdId, id);
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/{id}/consume")
    public ResponseEntity<ItemDto> consume(@RequestHeader("X-User-Id") String userId,
                                           @RequestHeader("X-Household-Id") String householdId,
                                           @PathVariable String id,
                                           @RequestBody(required = false) ConsumeRequest req) {
        // Present = deels verbruikt (item retour), empty = volledig verbruikt (weg).
        return inventoryService.consume(householdId, id, req)
                .<ResponseEntity<ItemDto>>map(ResponseEntity::ok)
                .orElseGet(() -> ResponseEntity.noContent().build());
    }

    /**
     * Splitsen (v0.1.23; structuurde hoeveelheid v0.1.32): een deel van
     * het item als nieuw voorraaditem afsplitsen (bv. "250 g wegnemen uit
     * 1 kg"). De server trekt af: het originele item houdt
     * {@code quantity − splitQuantity} en blijft op z'n locatie.
     */
    @PostMapping("/{id}/split")
    public ItemDto split(@RequestHeader("X-User-Id") String userId,
                         @RequestHeader("X-Household-Id") String householdId,
                         @PathVariable String id,
                         @Valid @RequestBody SplitRequest req) {
        return inventoryService.split(householdId, id, req);
    }
}
