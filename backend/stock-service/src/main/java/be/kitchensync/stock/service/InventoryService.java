package be.kitchensync.stock.service;

import be.kitchensync.stock.domain.InventoryItem;
import be.kitchensync.stock.repository.InventoryRepository;
import be.kitchensync.stock.repository.LocationRepository;
import be.kitchensync.stock.web.ApiException;
import be.kitchensync.stock.web.dto.ConsumeRequest;
import be.kitchensync.stock.web.dto.CreateItemRequest;
import be.kitchensync.stock.web.dto.ItemDto;
import be.kitchensync.stock.web.dto.PatchItemRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.UUID;

/**
 * Voorraad (API.md §6). Alle operaties zijn per tenant
 * ({@code X-Household-Id}); buiten-jouw-tenant = 404 (anti-lek).
 *
 * <p>Staging (v0.1.18): {@code locationId = null} = het item ligt nog in
 * de <b>Inname</b> (bv. net uit de winkel). Sorteren = {@code PATCH} met
 * een {@code locationId}; terugbrengen = {@code PATCH} met
 * {@code staged: true}.
 */
@Service
@Transactional
public class InventoryService {

    private final InventoryRepository inventory;
    private final LocationRepository locations;

    public InventoryService(InventoryRepository inventory, LocationRepository locations) {
        this.inventory = inventory;
        this.locations = locations;
    }

    // ── Lijsten ─────────────────────────────────────────────────────────

    /**
     * Voorraadlijst met filters (API.md §6):
     * <ul>
     *   <li>{@code locationId} — alleen items op die locatie,</li>
     *   <li>{@code staged=true|false} — alleen Intrek / alleen weggezet,</li>
     *   <li>{@code expiringWithin=N} — verval binnen N dagen (ook al verlopen — die gaan het hardst weg),</li>
     *   <li>{@code search} — tekst in de eigen naam of de hoeveelheid
     *       (producten uit de catalogus worden hier niet op naam
     *       opgezocht: die naam woont bij recipe-service).</li>
     * </ul>
     * Sortering: snelst verlopend eerst (zonder verval achteraan), daarna
     * nieuwste eerst.
     */
    @Transactional(readOnly = true)
    public List<ItemDto> list(String householdId,
                              String locationId,
                              Boolean staged,
                              Integer expiringWithinDays,
                              String search) {
        LocalDate expiryLimit = expiringWithinDays == null
                ? null
                : LocalDate.now().plusDays(expiringWithinDays);
        String needle = search == null ? null : search.trim().toLowerCase(Locale.ROOT);

        return inventory.findByHouseholdId(householdId).stream()
                .filter(item -> matchesLocation(item, locationId, staged))
                .filter(item -> expiryLimit == null
                        || (item.getExpiresAt() != null && !item.getExpiresAt().isAfter(expiryLimit)))
                .filter(item -> needle == null || matchesSearch(item, needle))
                .sorted(Comparator
                        .comparing(InventoryItem::getExpiresAt,
                                Comparator.nullsLast(Comparator.naturalOrder()))
                        .thenComparing(InventoryItem::getCreatedAt,
                                Comparator.nullsLast(Comparator.reverseOrder())))
                .map(ItemDto::from)
                .toList();
    }

    /** Spoedig verlopend voor het Home-dashboard (API.md §6). */
    @Transactional(readOnly = true)
    public List<ItemDto> expiring(String householdId, int days) {
        return list(householdId, null, null, days, null);
    }

    // ── Mutaties ────────────────────────────────────────────────────────

    public ItemDto create(String householdId, CreateItemRequest req) {
        if (req.productId() == null && req.customName() == null) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "Vermeld een product (productId) of een eigen naam (customName).");
        }
        if (req.customUnit() != null && !req.customUnit().isBlank() && req.customName() == null) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "customUnit vereist customName.");
        }
        if (req.locationId() != null && !req.locationId().isBlank()) {
            requireLocationInTenant(householdId, req.locationId());
        }

        InventoryItem item =
                new InventoryItem(UUID.randomUUID().toString(), householdId,
                        req.locationId() == null || req.locationId().isBlank() ? null : req.locationId());
        item.setProductId(req.productId());
        item.setCustomName(req.customName());
        item.setCustomUnit(req.customName() == null ? null : req.customUnit());
        item.setQuantityText(req.quantityText().trim());
        item.setExpiresAt(req.expiresAt());
        if (req.source() != null) {
            item.setSource(req.source().type(), req.source().mealId(), req.source().recipeId());
        }
        return ItemDto.from(inventory.save(item));
    }

    public ItemDto patch(String householdId, String id, PatchItemRequest req) {
        InventoryItem item = find(householdId, id);
        // staged wint van locationId: expliciet terugbrengen naar de Inname.
        if (Boolean.TRUE.equals(req.staged())) {
            item.setLocationId(null);
        } else if (req.locationId() != null && !req.locationId().isBlank()) {
            requireLocationInTenant(householdId, req.locationId());
            item.setLocationId(req.locationId());
        }
        if (req.quantityText() != null && !req.quantityText().isBlank()) {
            item.setQuantityText(req.quantityText().trim());
        }
        if (req.expiresAt() != null) {
            item.setExpiresAt(req.expiresAt());
        }
        return ItemDto.from(item);
    }

    public void delete(String householdId, String id) {
        inventory.delete(find(householdId, id));
    }

    /**
     * Consume-boeking tijdens de kookflow (API.md §6):
     * <ul>
     *   <li>zonder {@code quantityText} → <b>volledig</b> verbruiken (item
     *       verdwijnt, 204);</li>
     *   <li>met {@code quantityText} → <b>deels</b>: het item krijgt de
     *       overgebleven hoeveelheid (vrije tekst; de server rekent niet).</li>
     * </ul>
     */
    /**
     * @return het item met de overgebleven hoeveelheid (deels verbruikt → 200),
     *         of {@link Optional#empty()} bij volledig verbruiken (item weg → 204).
     *         De HTTP-mapping (200/204) is taak van de controller — de service
     *         draagt het domeinresultaat en geen statusflag.
     */
    public Optional<ItemDto> consume(String householdId, String id, ConsumeRequest req) {
        InventoryItem item = find(householdId, id);
        if (req == null || req.quantityText() == null || req.quantityText().isBlank()) {
            inventory.delete(item);
            return Optional.empty(); // item verdwenen
        }
        item.setQuantityText(req.quantityText().trim());
        return Optional.of(ItemDto.from(item));
    }

    // ── Tenancy ─────────────────────────────────────────────────────────

    private void requireLocationInTenant(String householdId, String locationId) {
        if (!locations.existsByIdAndHouseholdId(locationId, householdId)) {
            throw new ApiException(404, "RESOURCE_NOT_FOUND", "Onbekende opslaglocatie.");
        }
    }

    private InventoryItem find(String householdId, String id) {
        return inventory.findById(id)
                .filter(i -> i.getHouseholdId().equals(householdId))
                .orElseThrow(() ->
                        new ApiException(404, "RESOURCE_NOT_FOUND", "Er is geen voorraaditem met deze id."));
    }

    private static boolean matchesLocation(InventoryItem item, String locationId, Boolean staged) {
        if (locationId != null && !locationId.isBlank()) {
            return locationId.equals(item.getLocationId());
        }
        if (staged != null) {
            return staged == (item.getLocationId() == null);
        }
        return true;
    }

    private static boolean matchesSearch(InventoryItem item, String needle) {
        if (item.getCustomName() != null
                && item.getCustomName().toLowerCase(Locale.ROOT).contains(needle)) {
            return true;
        }
        return item.getQuantityText() != null
                && item.getQuantityText().toLowerCase(Locale.ROOT).contains(needle);
    }
}
