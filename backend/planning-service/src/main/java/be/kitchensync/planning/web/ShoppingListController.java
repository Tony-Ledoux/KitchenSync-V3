package be.kitchensync.planning.web;

import be.kitchensync.planning.service.MissingItemsService;
import be.kitchensync.planning.service.ShoppingListService;
import be.kitchensync.planning.sse.ShoppingListEvents;
import be.kitchensync.planning.web.dto.CreateShoppingItemRequest;
import be.kitchensync.planning.web.dto.FromMissingResponse;
import be.kitchensync.planning.web.dto.MissingItemsResponse;
import be.kitchensync.planning.web.dto.PatchShoppingItemRequest;
import be.kitchensync.planning.web.dto.ShoppingListItemDto;
import be.kitchensync.planning.web.dto.ShoppingListResponse;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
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
import org.springframework.web.servlet.mvc.method.annotation.SseEmitter;

import java.time.LocalDate;

/**
 * Boodschappenlijst (API.md §5, v0.1.34): CRUD + SSE-live-sync (§11) +
 * de missing-items-flow (toevoegen van de berekende tekorten).
 *
 * <p>Tenancy (AGENTS.md): {@code X-User-Id}/{@code X-Household-Id} komen
 * uitsluitend uit de gateway-header; buiten-je-tenant = 404.
 */
@RestController
@RequestMapping("/planning/shoppinglist")
public class ShoppingListController {

    private final ShoppingListService shopping;
    private final MissingItemsService missingItems;
    private final ShoppingListEvents events;

    public ShoppingListController(ShoppingListService shopping,
                                  MissingItemsService missingItems,
                                  ShoppingListEvents events) {
        this.shopping = shopping;
        this.missingItems = missingItems;
        this.events = events;
    }

    /** De volledige lijst (ook de re-sync-bron bij streamherstel, §11). */
    @GetMapping
    public ShoppingListResponse list(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId) {
        return shopping.list(householdId);
    }

    /** Een item toevoegen → {@code 201} + het item. SSE: {@code item-added}. */
    @PostMapping
    public ResponseEntity<ShoppingListItemDto> create(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @Valid @RequestBody CreateShoppingItemRequest req) {
        ShoppingListItemDto item = shopping.create(userId, householdId, req);
        return ResponseEntity.status(HttpStatus.CREATED).body(item);
    }

    /** Alleen meegegeven velden wijzigen. SSE: {@code item-changed}. */
    @PatchMapping("/{id}")
    public ShoppingListItemDto patch(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @PathVariable String id,
            @Valid @RequestBody(required = false) PatchShoppingItemRequest req) {
        return shopping.patch(userId, householdId, id, req);
    }

    /** Een item verwijderen → {@code 204}. SSE: {@code item-removed}. */
    @DeleteMapping("/{id}")
    public ResponseEntity<Void> delete(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @PathVariable String id) {
        shopping.delete(householdId, id);
        return ResponseEntity.noContent().build();
    }

    /** Alles wissen → {@code 204}. SSE: {@code list-cleared}. */
    @DeleteMapping
    public ResponseEntity<Void> clearAll(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId) {
        shopping.clearAll(householdId);
        return ResponseEntity.noContent().build();
    }

    /**
     * De berekende tekorten (missing-items) toevoegen aan de lijst;
     * items die al <b>ongevinkt</b> staan worden overgeslagen.
     * Body: {@code {from?}} (default = eerstvolgende maandag).
     */
    @PostMapping("/from-missing")
    public FromMissingResponse fromMissing(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @RequestBody(required = false) FromMissingRequest req) {
        LocalDate from = req == null ? null : req.from();
        MissingItemsResponse result = missingItems.compute(userId, householdId, from, true);
        return shopping.addFromMissing(userId, householdId, result.items());
    }

    /**
     * SSE-stream met alle boodschappenmutaties van dit huishouden (§11).
     * Blijft open totdat de client sluit; keep-alive = {@code pong}
     * elke 25 s (zie {@link ShoppingListEvents}).
     */
    @GetMapping(value = "/events", produces = MediaType.TEXT_EVENT_STREAM_VALUE)
    public SseEmitter events(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId) {
        return events.subscribe(householdId);
    }

    /** Body van {@code POST /planning/shoppinglist/from-missing}: {@code {from?}}. */
    public record FromMissingRequest(LocalDate from) {
    }
}
