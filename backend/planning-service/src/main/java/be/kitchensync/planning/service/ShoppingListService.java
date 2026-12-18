package be.kitchensync.planning.service;

import be.kitchensync.planning.domain.ShoppingListItem;
import be.kitchensync.planning.repository.ShoppingListRepository;
import be.kitchensync.planning.sse.ShoppingListEvents;
import be.kitchensync.planning.web.ApiException;
import be.kitchensync.planning.web.dto.CreateShoppingItemRequest;
import be.kitchensync.planning.web.dto.FromMissingResponse;
import be.kitchensync.planning.web.dto.MissingItemEntry;
import be.kitchensync.planning.web.dto.PatchShoppingItemRequest;
import be.kitchensync.planning.web.dto.ShoppingListItemDto;
import be.kitchensync.planning.web.dto.ShoppingListResponse;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.UUID;

/**
 * Boodschappenlijst-CRUD (API.md §5, v0.1.34): één gezamenlijke lijst
 * per huishouden, elk lid mag schrijven. Elke mutatie broadcast een
 * SSE-event naar alle openstaande streams van het huishouden (§11).
 *
 * <p>Tenancy (AGENTS.md): {@code householdId} komt uitsluitend uit de
 * gateway-header; buiten-je-tenant = 404 (anti-lek).
 *
 * <p>Simple ops (save/delete-van-entiteit) commit onmiddellijk, dus de
 * SSE-broadcast gaat ná het commit. Enkele uitzondering: de derived
 * bulk-delete in {@link #clearAll} vereist een transactie
 * ({@code @Transactional} op de methode); daar gaat de broadcast vooraf,
 * wat geen probleem is — de SSE-recovery is een volledige re-sync via
 * {@code GET /planning/shoppinglist} (§11), dus een client haalt altijd
 * de definitieve state op.
 */
@Service
public class ShoppingListService {

    private final ShoppingListRepository items;
    private final ShoppingListEvents events;

    public ShoppingListService(ShoppingListRepository items,
                               ShoppingListEvents events) {
        this.items = items;
        this.events = events;
    }

    /** {@code GET /planning/shoppinglist} — de volledige lijst (re-sync-bron). */
    public ShoppingListResponse list(String householdId) {
        List<ShoppingListItemDto> dtos = items
                .findByHouseholdIdOrderByCreatedAtAscIdAsc(householdId)
                .stream()
                .map(ShoppingListItemDto::from)
                .toList();
        return new ShoppingListResponse(dtos);
    }

    /** {@code POST /planning/shoppinglist} → het aangemaakte item. */
    public ShoppingListItemDto create(String userId, String householdId,
                                      CreateShoppingItemRequest req) {
        String name = normalizeName(req.name());
        Double quantity = req.quantity();
        String unit = req.unit() == null || req.unit().isBlank()
                ? null : req.unit().trim();
        if (quantity != null) {
            if (quantity <= 0) {
                throw new ApiException(400, "VALIDATION_ERROR",
                        "Het aantal moet groter dan 0 zijn.");
            }
            if (unit == null) {
                throw new ApiException(400, "VALIDATION_ERROR",
                        "Een aantal heeft een eenheid nodig (bv. \"gram\").");
            }
        }
        ShoppingListItem item = new ShoppingListItem(
                UUID.randomUUID().toString(), householdId, name, quantity, unit, userId);
        ShoppingListItem saved = items.save(item);
        events.broadcast(householdId, "item-added",
                Map.of("item", ShoppingListItemDto.from(saved)));
        return ShoppingListItemDto.from(saved);
    }

    /** {@code PATCH /planning/shoppinglist/{id}} — alleen meegegeven velden. */
    public ShoppingListItemDto patch(String userId, String householdId, String id,
                                     PatchShoppingItemRequest req) {
        ShoppingListItem item = find(householdId, id);
        if (req == null) {
            return ShoppingListItemDto.from(item);
        }
        if (req.name() != null) {
            item.setName(normalizeName(req.name()));
        }
        if (req.quantity() != null) {
            if (req.quantity() <= 0) {
                throw new ApiException(400, "VALIDATION_ERROR",
                        "Het aantal moet groter dan 0 zijn.");
            }
            item.setQuantity(req.quantity());
        }
        if (req.unit() != null) {
            item.setUnit(req.unit().isBlank() ? null : req.unit().trim());
        }
        // Eindsituatie controleren: een aantal zonder eenheid is ongeldig.
        if (item.getQuantity() != null && item.getUnit() == null) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "Een aantal heeft een eenheid nodig (bv. \"gram\").");
        }
        if (req.checked() != null) {
            item.setChecked(req.checked());
            // Vinken = de aanroeper; ontvinken wist de herkomst.
            item.setCheckedBy(req.checked() ? userId : null);
        }
        ShoppingListItem saved = items.save(item);
        events.broadcast(householdId, "item-changed",
                Map.of("item", ShoppingListItemDto.from(saved)));
        return ShoppingListItemDto.from(saved);
    }

    /** {@code DELETE /planning/shoppinglist/{id}}. */
    public void delete(String householdId, String id) {
        ShoppingListItem item = find(householdId, id);
        items.delete(item);
        events.broadcast(householdId, "item-removed",
                Map.of("id", item.getId(), "name", item.getName()));
    }

    /**
     * {@code DELETE /planning/shoppinglist} — alles wissen. De delete is
     * idempotent (0 rijen = no-op), dus we roepen hem altijd aan en
     * broadcasten onvoorwaardelijk {@code list-cleared}.
     */
    @Transactional
    public void clearAll(String householdId) {
        items.deleteByHouseholdId(householdId);
        events.broadcast(householdId, "list-cleared", Map.of());
    }

    /**
     * {@code POST /planning/shoppinglist/from-missing} — de berekende
     * tekorten toevoegen; items die al <b>ongevinkt</b> op de lijst
     * staan (zelfde naam, case-insensitief) worden overgeslagen.
     */
    public FromMissingResponse addFromMissing(String userId, String householdId,
                                              List<MissingItemEntry> missing) {
        List<String> existing = items
                .findByHouseholdIdOrderByCreatedAtAscIdAsc(householdId)
                .stream()
                .filter(i -> !i.isChecked())
                .map(i -> i.getName().toLowerCase())
                .toList();

        List<ShoppingListItemDto> added = new java.util.ArrayList<>();
        int skipped = 0;
        for (MissingItemEntry entry : missing) {
            if (existing.contains(entry.name().toLowerCase())) {
                skipped++;
                continue;
            }
            ShoppingListItem item = new ShoppingListItem(
                    UUID.randomUUID().toString(), householdId, entry.name(),
                    entry.quantity(), entry.unit(), userId);
            ShoppingListItem saved = items.save(item);
            events.broadcast(householdId, "item-added",
                    Map.of("item", ShoppingListItemDto.from(saved)));
            added.add(ShoppingListItemDto.from(saved));
        }
        added.sort(Comparator.comparing(ShoppingListItemDto::createdAt));
        return new FromMissingResponse(added, skipped);
    }

    private static String normalizeName(String raw) {
        if (raw == null || raw.isBlank()) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "De naam is verplicht.");
        }
        String name = raw.trim();
        if (name.length() > 100) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "De naam is te lang (max 100 tekens).");
        }
        return name;
    }

    private ShoppingListItem find(String householdId, String id) {
        if (id == null || !items.existsByIdAndHouseholdId(id, householdId)) {
            throw new ApiException(404, "RESOURCE_NOT_FOUND",
                    "Die boodschappenlijst-item bestaat niet in dit huishouden.");
        }
        return items.findById(id).orElseThrow(() ->
                new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Die boodschappenlijst-item bestaat niet in dit huishouden."));
    }
}
