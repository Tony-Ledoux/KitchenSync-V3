package be.kitchensync.stock.service;

import be.kitchensync.stock.domain.InventoryItem;
import be.kitchensync.stock.domain.ItemSourceType;
import be.kitchensync.stock.domain.LocationType;
import be.kitchensync.stock.domain.StorageLocation;
import be.kitchensync.stock.domain.DiscardLog;
import be.kitchensync.stock.domain.DiscardReason;
import be.kitchensync.stock.repository.DiscardLogRepository;
import be.kitchensync.stock.repository.InventoryRepository;
import be.kitchensync.stock.repository.LocationRepository;
import be.kitchensync.stock.web.ApiException;
import be.kitchensync.stock.web.dto.ConsumeRequest;
import be.kitchensync.stock.web.dto.CreateItemRequest;
import be.kitchensync.stock.web.dto.DiscardStatsDto;
import be.kitchensync.stock.web.dto.ItemDto;
import be.kitchensync.stock.web.dto.ItemSource;
import be.kitchensync.stock.web.dto.PatchItemRequest;
import be.kitchensync.stock.web.dto.SplitRequest;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * Unit-tests voor {@link InventoryService} (Mockito): tenancy,
 * staging-flow (locationId=null ↔ PATCH), consume-semantiek, filters,
 * en de voedselveiligheidsregels v0.1.23 (thaw-status, refreeze-guard,
 * split, restjes-default).
 */
@ExtendWith(MockitoExtension.class)
class InventoryServiceTest {

    private static final String HOUSEHOLD = "h-1";
    private static final String OTHER_TENANT = "h-ander";
    private static final String ITEM_ID = "inv-1";
    private static final String LOCATION_ID = "loc-1";
    private static final String FREEZER_ID = "loc-vriezer";
    private static final String FRIDGE_ID = "loc-koelkast";

    @Mock
    InventoryRepository inventory;
    @Mock
    LocationRepository locations;
    @Mock
    DiscardLogRepository discards;

    InventoryService service;

    @BeforeEach
    void setUp() {
        // Defaults per locatietype: koelkast 3, vriezer 90, kast 2, ander 2.
        service = new InventoryService(inventory, locations, discards, 3, 90, 2, 2);
    }

    private static InventoryItem item(String householdId, String locationId) {
        InventoryItem item = new InventoryItem(ITEM_ID, householdId, locationId);
        item.setCustomName("Melk");
        item.setUnit("fles");
        item.setQuantity(1);
        return item;
    }

    private static StorageLocation location(String id, String householdId, LocationType type) {
        return new StorageLocation(id, householdId, type, "toestel", "keuken");
    }

    // ── Create ──────────────────────────────────────────────────────────

    @Test
    void createWithoutLocationLandsInStaging() {
        when(inventory.save(any(InventoryItem.class))).thenAnswer(inv -> inv.getArgument(0));

        ItemDto dto = service.create(HOUSEHOLD,
                new CreateItemRequest(null, null, "Melk", 1.0, "fles", null, null, null, null));

        assertThat(dto.locationId()).isNull();
        assertThat(dto.customName()).isEqualTo("Melk");
        assertThat(dto.thawed()).isFalse();
    }

    @Test
    void createRequiresProductOrCustomName() {
        assertThatThrownBy(() -> service.create(HOUSEHOLD,
                new CreateItemRequest(null, null, null, 1.0, "stuks", null, null, null, null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> assertThat(((ApiException) ex).getStatus()).isEqualTo(400));
    }

    @Test
    void createWithForeignLocationThrows404() {
        when(locations.findById(LOCATION_ID)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> service.create(HOUSEHOLD,
                new CreateItemRequest(LOCATION_ID, null, "Melk", 1.0, "fles", null, null, null, null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> assertThat(((ApiException) ex).getStatus()).isEqualTo(404));
    }

    @Test
    void createWithOwnLocationSucceeds() {
        when(inventory.save(any(InventoryItem.class))).thenAnswer(inv -> inv.getArgument(0));
        when(locations.findById(LOCATION_ID))
                .thenReturn(Optional.of(location(LOCATION_ID, HOUSEHOLD, LocationType.IJSKAST)));

        ItemDto dto = service.create(HOUSEHOLD,
                new CreateItemRequest(LOCATION_ID, null, "Melk", 1.0, "fles", null, null, null, null));

        assertThat(dto.locationId()).isEqualTo(LOCATION_ID);
    }

    @Test
    void createStoresRestjesSource() {
        when(inventory.save(any(InventoryItem.class))).thenAnswer(inv -> inv.getArgument(0));

        ItemDto dto = service.create(HOUSEHOLD,
                new CreateItemRequest(null, null, "Groente-bitterballen", 6.0, "stuks",
                        LocalDate.of(2026, 12, 16),
                        new ItemSource(ItemSourceType.PREPARED_MEAL, "meal-1", "recipe-1"),
                        null, null));

        assertThat(dto.source()).isNotNull();
        assertThat(dto.source().type()).isEqualTo(ItemSourceType.PREPARED_MEAL);
        assertThat(dto.source().mealId()).isEqualTo("meal-1");
    }

    @Test
    void leftoversWithoutExpiryGetFridgeDefault() {
        when(inventory.save(any(InventoryItem.class))).thenAnswer(inv -> inv.getArgument(0));

        ItemDto dto = service.create(HOUSEHOLD,
                new CreateItemRequest(null, null, "Gekookte kip", 2.0, "porties",
                        null,
                        new ItemSource(ItemSourceType.PREPARED_MEAL, null, null),
                        null, null));

        assertThat(dto.expiresAt()).isEqualTo(LocalDate.now().plusDays(3));
    }

    @Test
    void leftoversInFreezerGetFreezerDefault() {
        when(inventory.save(any(InventoryItem.class))).thenAnswer(inv -> inv.getArgument(0));
        when(locations.findById(FREEZER_ID))
                .thenReturn(Optional.of(location(FREEZER_ID, HOUSEHOLD, LocationType.DIEPVRIEZER)));

        ItemDto dto = service.create(HOUSEHOLD,
                new CreateItemRequest(FREEZER_ID, null, "Gekookte kip", 2.0, "porties",
                        null,
                        new ItemSource(ItemSourceType.PREPARED_MEAL, null, null),
                        null, null));

        assertThat(dto.expiresAt()).isEqualTo(LocalDate.now().plusDays(90));
    }

    @Test
    void leftoversInCabinetGetCabinetDefaultShorterThanFridge() {
        when(inventory.save(any(InventoryItem.class))).thenAnswer(inv -> inv.getArgument(0));
        when(locations.findById("loc-kast"))
                .thenReturn(Optional.of(location("loc-kast", HOUSEHOLD, LocationType.KAST)));

        ItemDto dto = service.create(HOUSEHOLD,
                new CreateItemRequest("loc-kast", null, "Gekookte kip", 2.0, "porties",
                        null,
                        new ItemSource(ItemSourceType.PREPARED_MEAL, null, null),
                        null, null));

        assertThat(dto.expiresAt()).isEqualTo(LocalDate.now().plusDays(2));
        assertThat(dto.expiresAt()).isBefore(LocalDate.now().plusDays(3)); // < koelkast
    }

    @Test
    void leftoversWithExplicitExpiryKeepIt() {
        when(inventory.save(any(InventoryItem.class))).thenAnswer(inv -> inv.getArgument(0));
        LocalDate explicit = LocalDate.now().plusDays(1);

        ItemDto dto = service.create(HOUSEHOLD,
                new CreateItemRequest(null, null, "Gekookte kip", 2.0, "porties",
                        explicit,
                        new ItemSource(ItemSourceType.PREPARED_MEAL, null, null),
                        null, null));

        assertThat(dto.expiresAt()).isEqualTo(explicit);
    }

    // ── Patch: staging + tenancy ────────────────────────────────────────

    @Test
    void patchStagedTrueMovesBackToStagingEvenIfLocationGiven() {
        InventoryItem item = item(HOUSEHOLD, LOCATION_ID);
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));

        ItemDto dto = service.patch(HOUSEHOLD, ITEM_ID,
                new PatchItemRequest("loc-anders", true, null, null, null, null, null));

        assertThat(dto.locationId()).isNull();
        verify(locations, never()).findById("loc-anders"); // doel wordt genegeerd
    }

    @Test
    void patchToForeignLocationThrows404() {
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item(HOUSEHOLD, null)));
        when(locations.findById("loc-anders")).thenReturn(Optional.empty());

        assertThatThrownBy(() -> service.patch(HOUSEHOLD, ITEM_ID,
                new PatchItemRequest("loc-anders", null, null, null, null, null, null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> assertThat(((ApiException) ex).getStatus()).isEqualTo(404));
    }

    @Test
    void patchOfOtherTenantsItemThrows404() {
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item(OTHER_TENANT, null)));

        assertThatThrownBy(() -> service.patch(HOUSEHOLD, ITEM_ID,
                new PatchItemRequest(null, null, null, null, null, null, null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> assertThat(((ApiException) ex).getStatus()).isEqualTo(404));
    }

    // ── Thaw-status + refreeze-regel (v0.1.23) ──────────────────────────

    @Test
    void patchOutOfFreezerSetsThawed() {
        InventoryItem item = item(HOUSEHOLD, FREEZER_ID);
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));
        when(locations.findById(FREEZER_ID))
                .thenReturn(Optional.of(location(FREEZER_ID, HOUSEHOLD, LocationType.DIEPVRIEZER)));
        when(locations.findById(FRIDGE_ID))
                .thenReturn(Optional.of(location(FRIDGE_ID, HOUSEHOLD, LocationType.IJSKAST)));

        ItemDto dto = service.patch(HOUSEHOLD, ITEM_ID,
                new PatchItemRequest(FRIDGE_ID, null, null, null, null, null, null));

        assertThat(dto.locationId()).isEqualTo(FRIDGE_ID);
        assertThat(dto.thawed()).isTrue();
    }

    @Test
    void patchOutOfFreezerToStagingSetsThawed() {
        InventoryItem item = item(HOUSEHOLD, FREEZER_ID);
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));
        when(locations.findById(FREEZER_ID))
                .thenReturn(Optional.of(location(FREEZER_ID, HOUSEHOLD, LocationType.DIEPVRIEZER)));

        ItemDto dto = service.patch(HOUSEHOLD, ITEM_ID,
                new PatchItemRequest(null, true, null, null, null, null, null));

        assertThat(dto.locationId()).isNull();
        assertThat(dto.thawed()).isTrue();
    }

    @Test
    void patchIntoFreezerRequiresConfirmationWhenThawed() {
        InventoryItem item = item(HOUSEHOLD, FRIDGE_ID);
        item.setThawed(true);
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));
        when(locations.findById(FRIDGE_ID))
                .thenReturn(Optional.of(location(FRIDGE_ID, HOUSEHOLD, LocationType.IJSKAST)));
        when(locations.findById(FREEZER_ID))
                .thenReturn(Optional.of(location(FREEZER_ID, HOUSEHOLD, LocationType.DIEPVRIEZER)));

        assertThatThrownBy(() -> service.patch(HOUSEHOLD, ITEM_ID,
                new PatchItemRequest(FREEZER_ID, null, null, null, null, null, null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> {
                    ApiException api = (ApiException) ex;
                    assertThat(api.getStatus()).isEqualTo(409);
                    assertThat(api.getCode()).isEqualTo("REFREEZE_CONFIRMATION_REQUIRED");
                });
    }

    @Test
    void patchIntoFreezerAllowedWithConfirmation() {
        InventoryItem item = item(HOUSEHOLD, FRIDGE_ID);
        item.setThawed(true);
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));
        when(locations.findById(FRIDGE_ID))
                .thenReturn(Optional.of(location(FRIDGE_ID, HOUSEHOLD, LocationType.IJSKAST)));
        when(locations.findById(FREEZER_ID))
                .thenReturn(Optional.of(location(FREEZER_ID, HOUSEHOLD, LocationType.DIEPVRIEZER)));

        ItemDto dto = service.patch(HOUSEHOLD, ITEM_ID,
                new PatchItemRequest(FREEZER_ID, null, null, null, null, null, true));

        assertThat(dto.locationId()).isEqualTo(FREEZER_ID);
        assertThat(dto.thawed()).isTrue(); // historie blijft staan
    }

    @Test
    void patchIntoFreezerFreshItemAllowed() {
        InventoryItem item = item(HOUSEHOLD, FRIDGE_ID);
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));
        when(locations.findById(FRIDGE_ID))
                .thenReturn(Optional.of(location(FRIDGE_ID, HOUSEHOLD, LocationType.IJSKAST)));
        when(locations.findById(FREEZER_ID))
                .thenReturn(Optional.of(location(FREEZER_ID, HOUSEHOLD, LocationType.DIEPVRIEZER)));

        ItemDto dto = service.patch(HOUSEHOLD, ITEM_ID,
                new PatchItemRequest(FREEZER_ID, null, null, null, null, null, null));

        assertThat(dto.locationId()).isEqualTo(FREEZER_ID);
        assertThat(dto.thawed()).isFalse();
    }

    @Test
    void patchThawedOverrideCanBeCleared() {
        InventoryItem item = item(HOUSEHOLD, FRIDGE_ID);
        item.setThawed(true);
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));

        ItemDto dto = service.patch(HOUSEHOLD, ITEM_ID,
                new PatchItemRequest(null, null, null, null, false, null, null));

        assertThat(dto.thawed()).isFalse();
    }

    @Test
    void patchCanSetOpenedAt() {
        InventoryItem item = item(HOUSEHOLD, null);
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));

        ItemDto dto = service.patch(HOUSEHOLD, ITEM_ID,
                new PatchItemRequest(null, null, null, null, null, LocalDate.now(), null));

        assertThat(dto.openedAt()).isEqualTo(LocalDate.now());
    }

    // ── Deels verplaatst = geopend (v0.1.30) ────────────────────────────

    @Test
    void patchPartialMoveMarksUnopenedItemAsOpened() {
        InventoryItem item = item(HOUSEHOLD, FRIDGE_ID); // 1 fles
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));
        when(locations.findById(FRIDGE_ID))
                .thenReturn(Optional.of(location(FRIDGE_ID, HOUSEHOLD, LocationType.IJSKAST)));
        when(locations.findById(FREEZER_ID))
                .thenReturn(Optional.of(location(FREEZER_ID, HOUSEHOLD, LocationType.DIEPVRIEZER)));

        // Locatie-wissel mét nieuwe totale hoeveelheid = een deel is weggenomen.
        ItemDto dto = service.patch(HOUSEHOLD, ITEM_ID,
                new PatchItemRequest(FREEZER_ID, null, 0.75, null, null, null, null));

        assertThat(dto.locationId()).isEqualTo(FREEZER_ID);
        assertThat(dto.quantity()).isEqualTo(0.75);
        assertThat(dto.openedAt()).isEqualTo(LocalDate.now());
    }

    @Test
    void patchPartialMoveToStagingMarksUnopenedItemAsOpened() {
        InventoryItem item = item(HOUSEHOLD, FRIDGE_ID); // 1 fles
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));
        when(locations.findById(FRIDGE_ID))
                .thenReturn(Optional.of(location(FRIDGE_ID, HOUSEHOLD, LocationType.IJSKAST)));

        // Terug naar de Inname mét nieuwe hoeveelheid telt ook als deels.
        ItemDto dto = service.patch(HOUSEHOLD, ITEM_ID,
                new PatchItemRequest(null, true, 0.75, null, null, null, null));

        assertThat(dto.locationId()).isNull();
        assertThat(dto.openedAt()).isEqualTo(LocalDate.now());
    }

    @Test
    void patchFullMoveWithoutQuantityKeepsItemUnopened() {
        InventoryItem item = item(HOUSEHOLD, FRIDGE_ID);
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));
        when(locations.findById(FRIDGE_ID))
                .thenReturn(Optional.of(location(FRIDGE_ID, HOUSEHOLD, LocationType.IJSKAST)));
        when(locations.findById(FREEZER_ID))
                .thenReturn(Optional.of(location(FREEZER_ID, HOUSEHOLD, LocationType.DIEPVRIEZER)));

        // Volledige verplaatsing (geheel, nog verzegeld) = géén aangebroken.
        ItemDto dto = service.patch(HOUSEHOLD, ITEM_ID,
                new PatchItemRequest(FREEZER_ID, null, null, null, null, null, null));

        assertThat(dto.openedAt()).isNull();
    }

    @Test
    void patchPartialMoveKeepsExistingOpenedDate() {
        InventoryItem item = item(HOUSEHOLD, FRIDGE_ID); // 1 fles
        item.setOpenedAt(LocalDate.now().minusDays(3));
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));
        when(locations.findById(FRIDGE_ID))
                .thenReturn(Optional.of(location(FRIDGE_ID, HOUSEHOLD, LocationType.IJSKAST)));
        when(locations.findById(FREEZER_ID))
                .thenReturn(Optional.of(location(FREEZER_ID, HOUSEHOLD, LocationType.DIEPVRIEZER)));

        // De eerste openingsdatum blijft staan (geen reset naar vandaag).
        ItemDto dto = service.patch(HOUSEHOLD, ITEM_ID,
                new PatchItemRequest(FREEZER_ID, null, 0.75, null, null, null, null));

        assertThat(dto.openedAt()).isEqualTo(LocalDate.now().minusDays(3));
    }

    // ── Split (v0.1.23) ─────────────────────────────────────────────────

    @Test
    void splitOutOfFreezerThawsThePieceButNotTheOriginal() {
        InventoryItem item = item(HOUSEHOLD, FREEZER_ID);
        item.setCustomName("Bonengras");
        item.setUnit("g");
        item.setQuantity(1000); // 1 kg = 1000 g
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));
        when(inventory.save(any(InventoryItem.class))).thenAnswer(inv -> inv.getArgument(0));
        when(locations.findById(FREEZER_ID))
                .thenReturn(Optional.of(location(FREEZER_ID, HOUSEHOLD, LocationType.DIEPVRIEZER)));
        when(locations.findById(FRIDGE_ID))
                .thenReturn(Optional.of(location(FRIDGE_ID, HOUSEHOLD, LocationType.IJSKAST)));

        ItemDto piece = service.split(HOUSEHOLD, ITEM_ID,
                new SplitRequest(250.0, "g", FRIDGE_ID, null));

        assertThat(piece.customName()).isEqualTo("Bonengras");
        assertThat(piece.quantity()).isEqualTo(250.0);
        assertThat(piece.unit()).isEqualTo("g");
        assertThat(piece.locationId()).isEqualTo(FRIDGE_ID);
        assertThat(piece.thawed()).isTrue(); // stuk verlaat de vriezer
        assertThat(item.getQuantity()).isEqualTo(750.0); // origineel blijft in de vriezer
        assertThat(item.isThawed()).isFalse();
    }

    @Test
    void splitIntoFreezerOfThawedItemRequiresConfirmation() {
        InventoryItem item = item(HOUSEHOLD, FRIDGE_ID);
        item.setThawed(true);
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));
        when(locations.findById(FRIDGE_ID))
                .thenReturn(Optional.of(location(FRIDGE_ID, HOUSEHOLD, LocationType.IJSKAST)));
        when(locations.findById(FREEZER_ID))
                .thenReturn(Optional.of(location(FREEZER_ID, HOUSEHOLD, LocationType.DIEPVRIEZER)));

        assertThatThrownBy(() -> service.split(HOUSEHOLD, ITEM_ID,
                new SplitRequest(0.25, null, FREEZER_ID, null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> assertThat(((ApiException) ex).getCode()).isEqualTo(
                        "REFREEZE_CONFIRMATION_REQUIRED"));
    }

    @Test
    void splitOfFreshItemIntoFreezerIsAllowed() {
        InventoryItem item = item(HOUSEHOLD, FRIDGE_ID);
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));
        when(inventory.save(any(InventoryItem.class))).thenAnswer(inv -> inv.getArgument(0));
        when(locations.findById(FRIDGE_ID))
                .thenReturn(Optional.of(location(FRIDGE_ID, HOUSEHOLD, LocationType.IJSKAST)));
        when(locations.findById(FREEZER_ID))
                .thenReturn(Optional.of(location(FREEZER_ID, HOUSEHOLD, LocationType.DIEPVRIEZER)));

        ItemDto piece = service.split(HOUSEHOLD, ITEM_ID,
                new SplitRequest(0.25, null, FREEZER_ID, null));

        assertThat(piece.locationId()).isEqualTo(FREEZER_ID);
        assertThat(piece.thawed()).isFalse();
    }

    @Test
    void splitWithoutLocationsKeepsPieceInStaging() {
        InventoryItem item = item(HOUSEHOLD, FREEZER_ID);
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));
        when(inventory.save(any(InventoryItem.class))).thenAnswer(inv -> inv.getArgument(0));
        when(locations.findById(FREEZER_ID))
                .thenReturn(Optional.of(location(FREEZER_ID, HOUSEHOLD, LocationType.DIEPVRIEZER)));

        ItemDto piece = service.split(HOUSEHOLD, ITEM_ID,
                new SplitRequest(0.25, null, null, null));

        assertThat(piece.locationId()).isNull(); // Inname
        assertThat(piece.thawed()).isTrue(); // uit de vriezer gehaald
    }

    @Test
    void splitMarksUnopenedItemAsOpenedAndPieceInherits() {
        InventoryItem item = item(HOUSEHOLD, FRIDGE_ID);
        item.setCustomName("Bloem");
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));
        when(inventory.save(any(InventoryItem.class))).thenAnswer(inv -> inv.getArgument(0));
        when(locations.findById(FRIDGE_ID))
                .thenReturn(Optional.of(location(FRIDGE_ID, HOUSEHOLD, LocationType.IJSKAST)));

        ItemDto piece = service.split(HOUSEHOLD, ITEM_ID,
                new SplitRequest(0.25, null, null, null));

        // Splitsen = aangebroken (v0.1.30): origineel per definitie geopend.
        assertThat(item.getOpenedAt()).isEqualTo(LocalDate.now());
        // Het stuk is hetzelfde product → erft dezelfde geopend-datum.
        assertThat(piece.openedAt()).isEqualTo(LocalDate.now());
    }

    @Test
    void splitKeepsExistingOpenedDate() {
        InventoryItem item = item(HOUSEHOLD, FRIDGE_ID);
        item.setOpenedAt(LocalDate.now().minusDays(3));
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));
        when(inventory.save(any(InventoryItem.class))).thenAnswer(inv -> inv.getArgument(0));
        when(locations.findById(FRIDGE_ID))
                .thenReturn(Optional.of(location(FRIDGE_ID, HOUSEHOLD, LocationType.IJSKAST)));

        ItemDto piece = service.split(HOUSEHOLD, ITEM_ID,
                new SplitRequest(0.25, null, null, null));

        // De eerste openingsdatum blijft staan (geen reset naar vandaag).
        assertThat(item.getOpenedAt()).isEqualTo(LocalDate.now().minusDays(3));
        assertThat(piece.openedAt()).isEqualTo(LocalDate.now().minusDays(3));
    }

    @Test
    void splitRequiresPositiveSplitQuantity() {
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item(HOUSEHOLD, null)));

        assertThatThrownBy(() -> service.split(HOUSEHOLD, ITEM_ID,
                new SplitRequest(null, null, null, null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> assertThat(((ApiException) ex).getStatus()).isEqualTo(400));

        assertThatThrownBy(() -> service.split(HOUSEHOLD, ITEM_ID,
                new SplitRequest(0.0, null, null, null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> assertThat(((ApiException) ex).getStatus()).isEqualTo(400));
    }

    // ── Consume (thaw-status blijft onaangetast) ────────────────────────

    @Test
    void consumeWithoutQuantityDeletesItem() {
        InventoryItem item = item(HOUSEHOLD, null);
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));

        Optional<ItemDto> remaining = service.consume(HOUSEHOLD, ITEM_ID, new ConsumeRequest(null, null));

        assertThat(remaining).isEmpty(); // volledig verbruikt → controller mapt naar 204
        verify(inventory).delete(item);
    }

    @Test
    void consumeWithQuantitySetsRemainingAmount() {
        InventoryItem item = item(HOUSEHOLD, null);
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));

        Optional<ItemDto> remaining = service.consume(HOUSEHOLD, ITEM_ID, new ConsumeRequest(0.5, null));

        assertThat(remaining).isPresent(); // deels verbruikt → controller mapt naar 200 + item
        assertThat(item.getQuantity()).isEqualTo(0.5); // rest = 1 − 0.5 (fles)
        verify(inventory, never()).delete(any());
    }

    @Test
    void consumeKeepsThawedStatusAndLocation() {
        InventoryItem item = item(HOUSEHOLD, FRIDGE_ID);
        item.setThawed(true);
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));

        Optional<ItemDto> remaining = service.consume(HOUSEHOLD, ITEM_ID, new ConsumeRequest(0.5, null));

        assertThat(remaining).isPresent();
        assertThat(remaining.get().thawed()).isTrue();
        assertThat(remaining.get().locationId()).isEqualTo(FRIDGE_ID);
    }

    @Test
    void consumeUsedAllDeletesItem() {
        InventoryItem item = item(HOUSEHOLD, null); // 1 fles
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));

        Optional<ItemDto> remaining = service.consume(HOUSEHOLD, ITEM_ID, new ConsumeRequest(1.0, null));

        assertThat(remaining).isEmpty(); // rest = 0 → item verdwenen (204)
        verify(inventory).delete(item);
    }

    @Test
    void consumeMoreThanAvailableThrows400() {
        InventoryItem item = item(HOUSEHOLD, null); // 1 fles
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));

        assertThatThrownBy(() -> service.consume(HOUSEHOLD, ITEM_ID, new ConsumeRequest(1.5, null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> assertThat(((ApiException) ex).getStatus()).isEqualTo(400));
        verify(inventory, never()).delete(any());
    }

    @Test
    void consumeWithMismatchedUnitThrows400() {
        InventoryItem item = item(HOUSEHOLD, null); // unit = "fles"
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));

        assertThatThrownBy(() -> service.consume(HOUSEHOLD, ITEM_ID, new ConsumeRequest(0.5, "gram")))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> assertThat(((ApiException) ex).getStatus()).isEqualTo(400));
    }

    // ── Lijst: filters + sortering ──────────────────────────────────────

    @Test
    void listFiltersStagingSearchAndExpiry() {
        InventoryItem staged = item(HOUSEHOLD, null);
        staged.setCustomName("Melk");
        InventoryItem placed = item(HOUSEHOLD, LOCATION_ID);
        placed.setCustomName("Bananen");
        placed.setExpiresAt(LocalDate.now().plusDays(30));
        InventoryItem expiring = item(HOUSEHOLD, LOCATION_ID);
        expiring.setCustomName("Kaas");
        expiring.setExpiresAt(LocalDate.now().plusDays(2));
        when(inventory.findByHouseholdId(HOUSEHOLD)).thenReturn(List.of(staged, placed, expiring));

        // Alleen Inname.
        assertThat(service.list(HOUSEHOLD, null, true, null, null))
                .extracting(ItemDto::id).containsExactly(ITEM_ID);

        // Alleen weggezet.
        assertThat(service.list(HOUSEHOLD, null, false, null, null))
                .hasSize(2);

        // Expiring binnen 7 dagen: alleen Kaas (verloopt over 2 dagen),
        // Bananen (over 30 dagen) valt eruit.
        assertThat(service.list(HOUSEHOLD, null, null, 7, null))
                .hasSize(1)
                .first()
                .satisfies(dto -> assertThat(dto.customName()).isEqualTo("Kaas"));

        // Zoeken op naam (case-insensitief).
        assertThat(service.list(HOUSEHOLD, null, null, null, "mELK"))
                .hasSize(1);
    }

    @Test
    void listSortsSoonestExpiringFirst() {
        InventoryItem later = item(HOUSEHOLD, null);
        later.setExpiresAt(LocalDate.now().plusDays(30));
        InventoryItem soon = item(HOUSEHOLD, null);
        soon.setExpiresAt(LocalDate.now().plusDays(1));
        InventoryItem none = item(HOUSEHOLD, null);
        none.setExpiresAt(null);
        when(inventory.findByHouseholdId(HOUSEHOLD)).thenReturn(List.of(later, none, soon));

        // Zelfde id (geen mock-distinctie nodig) — de volgorde toetsen via customName.
        later.setCustomName("later");
        soon.setCustomName("soon");
        none.setCustomName("none");

        List<ItemDto> sorted = service.list(HOUSEHOLD, null, null, null, null);
        assertThat(sorted).extracting(ItemDto::customName).containsExactly("soon", "later", "none");
    }

    // ── Discard-log (v0.1.35) ───────────────────────────────────────────

    @Test
    void deleteExpiredItemLogsExpired() {
        InventoryItem item = item(HOUSEHOLD, LOCATION_ID);
        item.setExpiresAt(LocalDate.now().minusDays(1)); // al verlopen
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));
        when(discards.save(any(DiscardLog.class))).thenAnswer(inv -> inv.getArgument(0));

        service.delete(HOUSEHOLD, ITEM_ID);

        verify(discards).save(org.mockito.ArgumentMatchers.argThat(log ->
                log.getReason() == DiscardReason.EXPIRED
                        && "Melk".equals(log.getItemName())
                        && HOUSEHOLD.equals(log.getHouseholdId())));
        verify(inventory).delete(item);
    }

    @Test
    void deleteUnexpiredItemLogsDiscarded() {
        InventoryItem item = item(HOUSEHOLD, LOCATION_ID);
        item.setExpiresAt(LocalDate.now().plusDays(5)); // nog goed
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));
        when(discards.save(any(DiscardLog.class))).thenAnswer(inv -> inv.getArgument(0));

        service.delete(HOUSEHOLD, ITEM_ID);

        verify(discards).save(org.mockito.ArgumentMatchers.argThat(log ->
                log.getReason() == DiscardReason.DISCARDED
                        && "Melk".equals(log.getItemName())));
        verify(inventory).delete(item);
    }

    @Test
    void deleteItemWithoutExpiryLogsDiscarded() {
        InventoryItem item = item(HOUSEHOLD, LOCATION_ID);
        item.setExpiresAt(null); // geen verval → niet "verlopen"
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));
        when(discards.save(any(DiscardLog.class))).thenAnswer(inv -> inv.getArgument(0));

        service.delete(HOUSEHOLD, ITEM_ID);

        verify(discards).save(org.mockito.ArgumentMatchers.argThat(log ->
                log.getReason() == DiscardReason.DISCARDED));
        verify(inventory).delete(item);
    }

    @Test
    void deleteForeignTenantThrows404WithoutLog() {
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item(OTHER_TENANT, LOCATION_ID)));

        assertThatThrownBy(() -> service.delete(HOUSEHOLD, ITEM_ID))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> assertThat(((ApiException) ex).getStatus()).isEqualTo(404));
        verify(discards, never()).save(any(DiscardLog.class));
    }

    @Test
    void consumeFullDeletionDoesNotLogDiscard() {
        InventoryItem item = item(HOUSEHOLD, LOCATION_ID);
        item.setExpiresAt(LocalDate.now().minusDays(1)); // ook verlopen → mag níét loggen
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));

        assertThat(service.consume(HOUSEHOLD, ITEM_ID, null)).isEmpty();

        // Consume = verbruiken, géén afval → géén discard-log.
        verify(discards, never()).save(any(DiscardLog.class));
        verify(inventory).delete(item);
    }

    @Test
    void discardStatsBucketsByWindow() {
        java.time.Instant now = java.time.Instant.now();
        List<DiscardLog> logs = List.of(
                new DiscardLog(HOUSEHOLD, "A", 1, "stuks",
                        DiscardReason.EXPIRED, now.minusSeconds(2L * 24 * 3600)),      // 2 d geleden → week + maand + jaar
                new DiscardLog(HOUSEHOLD, "B", 1, "stuks",
                        DiscardReason.DISCARDED, now.minusSeconds(20L * 24 * 3600)),    // 20 d geleden → maand + jaar (buiten week)
                new DiscardLog(HOUSEHOLD, "C", 1, "stuks",
                        DiscardReason.EXPIRED, now.minusSeconds(400L * 24 * 3600)));     // 400 d geleden → buiten alle vensters
        when(discards.findByHouseholdIdAndDiscardedAtAfter(
                org.mockito.ArgumentMatchers.eq(HOUSEHOLD), org.mockito.ArgumentMatchers.any()))
                .thenReturn(logs);

        DiscardStatsDto stats = service.discardStats(HOUSEHOLD);

        // week: alleen A (expired)
        assertThat(stats.week().expired()).isEqualTo(1);
        assertThat(stats.week().discarded()).isZero();
        // maand: A (expired) + B (discarded)
        assertThat(stats.month().expired()).isEqualTo(1);
        assertThat(stats.month().discarded()).isEqualTo(1);
        // jaar: A + B (C is 400 d geleden, buiten de 365)
        assertThat(stats.year().expired()).isEqualTo(1);
        assertThat(stats.year().discarded()).isEqualTo(1);
    }

}
