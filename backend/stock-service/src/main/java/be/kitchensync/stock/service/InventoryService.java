package be.kitchensync.stock.service;

import be.kitchensync.stock.domain.InventoryItem;
import be.kitchensync.stock.domain.ItemSourceType;
import be.kitchensync.stock.domain.LocationType;
import be.kitchensync.stock.domain.StorageLocation;
import be.kitchensync.stock.repository.InventoryRepository;
import be.kitchensync.stock.repository.LocationRepository;
import be.kitchensync.stock.web.ApiException;
import be.kitchensync.stock.web.dto.ConsumeRequest;
import be.kitchensync.stock.web.dto.CreateItemRequest;
import be.kitchensync.stock.web.dto.ItemDto;
import be.kitchensync.stock.web.dto.PatchItemRequest;
import be.kitchensync.stock.web.dto.SplitRequest;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.time.LocalDate;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;
import java.util.Map;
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
 *
 * <p>Voedselveiligheid (v0.1.23):
 * <ul>
 *   <li><b>Ontdooien</b> — een item dat uit een {@code DIEPVRIEZER}-locatie
 *       verplaatst wordt, krijgt automatisch {@code thawed = true}.
 *       {@code consume} raakt de status níét aan (de rest blijft "bevrozen").</li>
 *   <li><b>Refreeze-regel</b> — verplaatsen <b>naar</b> een vriezer terwijl
 *       {@code thawed = true} wordt afgewezen met
 *       {@code 409 REFREEZE_CONFIRMATION_REQUIRED}; met
 *       {@code confirmRefreeze: true} is het toegestaan (user bevestigt).</li>
 *   <li><b>Restjes-default</b> — {@code PREPARED_MEAL} zonder {@code expiresAt}
 *       krijgt vandaag + {@code stock.leftovers-default-days.<locatietype>}
 *       (koelkast 3, vriezer 90, kast/ander 2; Inname = koelkast). Een
 *       expliciete {@code expiresAt} van de user wint altijd.</li>
 *   <li><b>Geopend / in opslag</b> — {@code openedAt} (user-actie) en
 *       {@code placedAt} (automatisch bij elke locatie-wissel) worden
 *       meegeleverd in het item.</li>
 *   <li><b>Geopend bij splitsen (v0.1.30)</b> — {@code split} (deels
 *       verplaatsen) is per definitie aangebroken: het originele item
 *       krijgt {@code openedAt = vandaag} als het nog níét geopend was
 *       (de eerste openingsdatum blijft staan); het nieuwe stuk erfde die
 *       status.</li>
 * </ul>
 */
@Service
@Transactional
public class InventoryService {

    private final InventoryRepository inventory;
    private final LocationRepository locations;

    /**
     * Standaard-verval per locatietype voor gekookte restjes zonder
     * expliciete datum (v0.1.23). Inname (nog geen locatie) telt mee als
     * koelkast — het conservatieve geval, want het item ligt uit de koeling.
     */
    private final Map<LocationType, Integer> leftoverDefaultDays;

    public InventoryService(InventoryRepository inventory,
                            LocationRepository locations,
                            @Value("${stock.leftovers-default-days.IJSKAST:3}") int fridge,
                            @Value("${stock.leftovers-default-days.DIEPVRIEZER:90}") int freezer,
                            @Value("${stock.leftovers-default-days.KAST:2}") int cabinet,
                            @Value("${stock.leftovers-default-days.ANDER:2}") int other) {
        this.inventory = inventory;
        this.locations = locations;
        this.leftoverDefaultDays = Map.of(
                LocationType.IJSKAST, fridge,
                LocationType.DIEPVRIEZER, freezer,
                LocationType.KAST, cabinet,
                LocationType.ANDER, other);
    }

    // ── Lijsten ─────────────────────────────────────────────────────────

    /**
     * Voorraadlijst met filters (API.md §6):
     * <ul>
     *   <li>{@code locationId} — alleen items op die locatie,</li>
     *   <li>{@code staged=true|false} — alleen Inname / alleen weggezet,</li>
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
        // Aangegeven locatie moet van dit huishouden zijn (anders 404);
        // het type is óók nodig voor het restjes-default-verval.
        StorageLocation location = null;
        if (req.locationId() != null && !req.locationId().isBlank()) {
            location = requireLocationInTenant(householdId, req.locationId());
        }

        // Restjes-default (v0.1.23): gekookt eten heeft van nature een korte
        // houdbaarheid — een afwezige vervaldatum vullen we in (per
        // locatietype) zodat het item niet "eeuwig" meedoet in de voorraad.
        LocalDate expiresAt = req.expiresAt();
        if (expiresAt == null && req.source() != null
                && req.source().type() == ItemSourceType.PREPARED_MEAL) {
            LocationType type = location == null
                    ? LocationType.IJSKAST // Inname = uit de koeling → conservatief
                    : location.getType();
            int days = leftoverDefaultDays.getOrDefault(type,
                    leftoverDefaultDays.get(LocationType.IJSKAST));
            expiresAt = LocalDate.now().plusDays(days);
        }

        InventoryItem item =
                new InventoryItem(UUID.randomUUID().toString(), householdId,
                        req.locationId() == null || req.locationId().isBlank() ? null : req.locationId());
        item.setProductId(req.productId());
        item.setCustomName(req.customName());
        item.setCustomUnit(req.customName() == null ? null : req.customUnit());
        item.setQuantityText(req.quantityText().trim());
        item.setExpiresAt(expiresAt);
        item.setThawed(Boolean.TRUE.equals(req.thawed()));
        item.setOpenedAt(req.openedAt());
        item.setPlacedAt(Instant.now());
        if (req.source() != null) {
            item.setSource(req.source().type(), req.source().mealId(), req.source().recipeId());
        }
        return ItemDto.from(inventory.save(item));
    }

    /**
     * PATCH (API.md §6): alleen de meegegeven velden.
     *
     * <p>Geopend (v0.1.30): <b>deels verplaatsen</b> is per definitie
     * aangebroken — een locatie-wissel (<i>ook</i> terug naar de Inname)
     * mét een nieuwe {@code quantityText} betekent dat een deel weg is
     * genomen: het item krijgt {@code openedAt = vandaag} als het nog níét
     * geopend was (de eerste openingsdatum blijft staan). Een volledige
     * verplaatsing (zonder hoeveelheid) raakt de status níét aan.
     */
    public ItemDto patch(String householdId, String id, PatchItemRequest req) {
        InventoryItem item = find(householdId, id);

        StorageLocation current = currentLocation(householdId, item.getLocationId());
        boolean currentlyFreezer = current != null && current.getType() == LocationType.DIEPVRIEZER;

        boolean locationChanged = false;
        if (Boolean.TRUE.equals(req.staged())) {
            // Terug naar de Inname = het item verlaat (mogelijk) de vriezer.
            if (currentlyFreezer) {
                item.setThawed(true);
            }
            item.setLocationId(null);
            item.setPlacedAt(Instant.now());
            locationChanged = true;
        } else if (req.locationId() != null && !req.locationId().isBlank()
                && !req.locationId().equals(item.getLocationId())) {
            StorageLocation target = requireLocationInTenant(householdId, req.locationId());
            if (currentlyFreezer) {
                item.setThawed(true);
            }
            requireRefreezeAllowed(target, item.isThawed(), req.confirmRefreeze());
            item.setLocationId(req.locationId());
            item.setPlacedAt(Instant.now());
            locationChanged = true;
        }
        if (req.thawed() != null) {
            // User-override wint van de automatische regel.
            item.setThawed(req.thawed());
        }
        if (req.openedAt() != null) {
            item.setOpenedAt(req.openedAt());
        }
        // Geopend (v0.1.30): locatie-wissel + nieuwe hoeveelheid = deels
        // verplaatst = aangebroken. De eerste openingsdatum blijft staan.
        if (locationChanged && req.openedAt() == null
                && req.quantityText() != null && !req.quantityText().isBlank()) {
            if (item.getOpenedAt() == null) {
                item.setOpenedAt(LocalDate.now());
            }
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
     * Splitsen (v0.1.23): een deel van het item afsplitsen als nieuw
     * voorraaditem (bv. "250 g wegnemen uit 1 kg bevrozen bonen").
     *
     * <p>De client stuurt <b>beide</b> hoeveelheden ({@code split} rekent
     * niet): het origineel krijgt {@code originalQuantityText} en blijft op
     * z'n locatie; het nieuwe item krijgt {@code splitQuantityText} en de
     * aangegeven {@code locationId} (afwezig = Inname).
     *
     * <p>Ontdooien: het nieuwe item is {@code thawed} als het origineel dat
     * al was, óf het stuk uit een vriezer gehaald is en níét terug in een
     * vriezer gaat. De refreeze-regel geldt ook voor de plaatsing van het
     * nieuwe item.
     *
     * <p>Geopend (v0.1.30): splitsen (deels verplaatsen) is per definitie
     * <b>aangebroken</b> — het originele item krijgt {@code openedAt =
     * vandaag} als het nog níét geopend was; de eerste openingsdatum blijft
     * staan. Het nieuwe stuk is hetzelfde product en erfde die
     * geopend-status (zelfde datum).
     */
    public ItemDto split(String householdId, String id, SplitRequest req) {
        InventoryItem item = find(householdId, id);
        if (req.originalQuantityText() == null || req.originalQuantityText().isBlank()
                || req.splitQuantityText() == null || req.splitQuantityText().isBlank()) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "Geef zowel de overgebleven als de af te splitsen hoeveelheid op.");
        }

        StorageLocation current = currentLocation(householdId, item.getLocationId());
        boolean currentlyFreezer = current != null && current.getType() == LocationType.DIEPVRIEZER;

        boolean hasTarget = req.locationId() != null && !req.locationId().isBlank();
        StorageLocation target = hasTarget
                ? requireLocationInTenant(householdId, req.locationId())
                : null;
        boolean targetIsFreezer = target != null && target.getType() == LocationType.DIEPVRIEZER;

        // Het stuk verlaat de vriezer en gaat níét (terug) in een vriezer
        // → het is ontdooide. Doellocatie afwezig = Inname = buiten de
        // vriezer, dus die telt mee als "verlaat de vriezer".
        boolean newThawed = item.isThawed() || (currentlyFreezer && !targetIsFreezer);
        if (target != null) {
            requireRefreezeAllowed(target, newThawed, req.confirmRefreeze());
        }

        // Geopend (v0.1.30): splitsen = aangebroken. De eerste
        // openingsdatum blijft staan; het stuk (hetzelfde product) erfde
        // die status via de kopie hieronder.
        if (item.getOpenedAt() == null) {
            item.setOpenedAt(LocalDate.now());
        }

        InventoryItem piece = new InventoryItem(
                UUID.randomUUID().toString(), householdId,
                hasTarget ? req.locationId() : null);
        piece.setProductId(item.getProductId());
        piece.setCustomName(item.getCustomName());
        piece.setCustomUnit(item.getCustomUnit());
        piece.setQuantityText(req.splitQuantityText().trim());
        piece.setExpiresAt(item.getExpiresAt());
        piece.setThawed(newThawed);
        piece.setOpenedAt(item.getOpenedAt());
        piece.setPlacedAt(Instant.now());
        if (item.getSourceType() != null) {
            piece.setSource(item.getSourceType(), item.getSourceMealId(), item.getSourceRecipeId());
        }

        item.setQuantityText(req.originalQuantityText().trim());
        return ItemDto.from(inventory.save(piece));
    }

    /**
     * Consume-boeking tijdens de kookflow (API.md §6):
     * <ul>
     *   <li>zonder {@code quantityText} → <b>volledig</b> verbruiken (item
     *       verdwijnt, 204);</li>
     *   <li>met {@code quantityText} → <b>deels</b>: het item krijgt de
     *       overgebleven hoeveelheid (vrije tekst; de server rekent niet).</li>
     * </ul>
     * Verbruiken raakt <b>niet</b> de ontdooide-status of locatie aan: de
     * overgebleven hoeveelheid ligt waar het item al lag (bv. nog steeds
     * bevrozen in de vriezer).
     *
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

    // ── Voedselveiligheidshulpjes ───────────────────────────────────────

    /**
     * Refreeze-regel (v0.1.23): een ontdooide item in een vriezer =
     * {@code 409 REFREEZE_CONFIRMATION_REQUIRED}, tenzij de aanroeper het
     * expliciet bevestigt ({@code confirmRefreeze}). Een nog niet ontdooide
     * (frisse) item mag gewoon in de vriezer.
     */
    private void requireRefreezeAllowed(StorageLocation target, boolean thawed, Boolean confirmRefreeze) {
        if (target.getType() == LocationType.DIEPVRIEZER && thawed
                && !Boolean.TRUE.equals(confirmRefreeze)) {
            throw new ApiException(409, "REFREEZE_CONFIRMATION_REQUIRED",
                    "Ontdooide producten kunnen niet opnieuw in de vriezer — "
                            + "bevestig deze actie expliciet.");
        }
    }

    // ── Tenancy ─────────────────────────────────────────────────────────

    /**
     * Locatie van dit huishouden opzoeken (anders 404, anti-lek) én
     * teruggeven — de service heeft het type nodig voor de thaw-regels.
     */
    private StorageLocation requireLocationInTenant(String householdId, String locationId) {
        return locations.findById(locationId)
                .filter(l -> l.getHouseholdId().equals(householdId))
                .orElseThrow(() ->
                        new ApiException(404, "RESOURCE_NOT_FOUND", "Onbekende opslaglocatie."));
    }

    /** Huidige locatie van een item (of {@code null} = Inname); geen 404. */
    private StorageLocation currentLocation(String householdId, String locationId) {
        if (locationId == null || locationId.isBlank()) {
            return null;
        }
        return locations.findById(locationId)
                .filter(l -> l.getHouseholdId().equals(householdId))
                .orElse(null);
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
