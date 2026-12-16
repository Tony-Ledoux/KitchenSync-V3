package be.kitchensync.stock.service;

import be.kitchensync.stock.domain.InventoryItem;
import be.kitchensync.stock.domain.ItemSourceType;
import be.kitchensync.stock.repository.InventoryRepository;
import be.kitchensync.stock.repository.LocationRepository;
import be.kitchensync.stock.web.ApiException;
import be.kitchensync.stock.web.dto.ConsumeRequest;
import be.kitchensync.stock.web.dto.CreateItemRequest;
import be.kitchensync.stock.web.dto.ItemDto;
import be.kitchensync.stock.web.dto.ItemSource;
import be.kitchensync.stock.web.dto.PatchItemRequest;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * Unit-tests voor {@link InventoryService} (Mockito): tenancy,
 * staging-flow (locationId=null ↔ PATCH), consume-semantiek en filters.
 */
@ExtendWith(MockitoExtension.class)
class InventoryServiceTest {

    private static final String HOUSEHOLD = "h-1";
    private static final String OTHER_TENANT = "h-ander";
    private static final String ITEM_ID = "inv-1";
    private static final String LOCATION_ID = "loc-1";

    @Mock
    InventoryRepository inventory;
    @Mock
    LocationRepository locations;

    InventoryService service;

    @BeforeEach
    void setUp() {
        service = new InventoryService(inventory, locations);
    }

    private static InventoryItem item(String householdId, String locationId) {
        InventoryItem item = new InventoryItem(ITEM_ID, householdId, locationId);
        item.setCustomName("Melk");
        item.setQuantityText("1 fles");
        return item;
    }

    @Test
    void createWithoutLocationLandsInStaging() {
        when(inventory.save(any(InventoryItem.class))).thenAnswer(inv -> inv.getArgument(0));

        ItemDto dto = service.create(HOUSEHOLD,
                new CreateItemRequest(null, null, "Melk", "fles", "1 fles", null, null));

        assertThat(dto.locationId()).isNull();
        assertThat(dto.customName()).isEqualTo("Melk");
    }

    @Test
    void createRequiresProductOrCustomName() {
        assertThatThrownBy(() -> service.create(HOUSEHOLD,
                new CreateItemRequest(null, null, null, null, "1", null, null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> assertThat(((ApiException) ex).getStatus()).isEqualTo(400));
    }

    @Test
    void createWithForeignLocationThrows404() {
        when(locations.existsByIdAndHouseholdId(LOCATION_ID, HOUSEHOLD)).thenReturn(false);

        assertThatThrownBy(() -> service.create(HOUSEHOLD,
                new CreateItemRequest(LOCATION_ID, null, "Melk", null, "1 fles", null, null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> assertThat(((ApiException) ex).getStatus()).isEqualTo(404));
    }

    @Test
    void createWithOwnLocationSucceeds() {
        when(inventory.save(any(InventoryItem.class))).thenAnswer(inv -> inv.getArgument(0));
        when(locations.existsByIdAndHouseholdId(LOCATION_ID, HOUSEHOLD)).thenReturn(true);

        ItemDto dto = service.create(HOUSEHOLD,
                new CreateItemRequest(LOCATION_ID, null, "Melk", null, "1 fles", null, null));

        assertThat(dto.locationId()).isEqualTo(LOCATION_ID);
    }

    @Test
    void createStoresRestjesSource() {
        when(inventory.save(any(InventoryItem.class))).thenAnswer(inv -> inv.getArgument(0));

        ItemDto dto = service.create(HOUSEHOLD,
                new CreateItemRequest(null, null, "Groente-bitterballen", "stuks", "6 stuks",
                        LocalDate.of(2026, 12, 16),
                        new ItemSource(ItemSourceType.PREPARED_MEAL, "meal-1", "recipe-1")));

        assertThat(dto.source()).isNotNull();
        assertThat(dto.source().type()).isEqualTo(ItemSourceType.PREPARED_MEAL);
        assertThat(dto.source().mealId()).isEqualTo("meal-1");
    }

    @Test
    void patchStagedTrueMovesBackToStagingEvenIfLocationGiven() {
        InventoryItem item = item(HOUSEHOLD, LOCATION_ID);
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));

        ItemDto dto = service.patch(HOUSEHOLD, ITEM_ID,
                new PatchItemRequest("loc-anders", true, null, null));

        assertThat(dto.locationId()).isNull();
        verify(locations, never()).existsByIdAndHouseholdId(anyString(), anyString());
    }

    @Test
    void patchToForeignLocationThrows404() {
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item(HOUSEHOLD, null)));
        when(locations.existsByIdAndHouseholdId("loc-anders", HOUSEHOLD)).thenReturn(false);

        assertThatThrownBy(() -> service.patch(HOUSEHOLD, ITEM_ID,
                new PatchItemRequest("loc-anders", null, null, null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> assertThat(((ApiException) ex).getStatus()).isEqualTo(404));
    }

    @Test
    void patchOfOtherTenantsItemThrows404() {
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item(OTHER_TENANT, null)));

        assertThatThrownBy(() -> service.patch(HOUSEHOLD, ITEM_ID,
                new PatchItemRequest(null, null, "x", null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> assertThat(((ApiException) ex).getStatus()).isEqualTo(404));
    }

    @Test
    void consumeWithoutQuantityDeletesItem() {
        InventoryItem item = item(HOUSEHOLD, null);
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));

        Optional<ItemDto> remaining = service.consume(HOUSEHOLD, ITEM_ID, new ConsumeRequest(null));

        assertThat(remaining).isEmpty(); // volledig verbruikt → controller mapt naar 204
        verify(inventory).delete(item);
    }

    @Test
    void consumeWithQuantitySetsRemainingAmount() {
        InventoryItem item = item(HOUSEHOLD, null);
        when(inventory.findById(ITEM_ID)).thenReturn(Optional.of(item));

        Optional<ItemDto> remaining = service.consume(HOUSEHOLD, ITEM_ID, new ConsumeRequest("1 stuks"));

        assertThat(remaining).isPresent(); // deels verbruikt → controller mapt naar 200 + item
        assertThat(item.getQuantityText()).isEqualTo("1 stuks");
        verify(inventory, never()).delete(any());
    }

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
}
