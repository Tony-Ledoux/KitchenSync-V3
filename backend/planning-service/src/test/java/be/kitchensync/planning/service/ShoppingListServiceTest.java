package be.kitchensync.planning.service;

import be.kitchensync.planning.domain.ShoppingListItem;
import be.kitchensync.planning.repository.ShoppingListRepository;
import be.kitchensync.planning.sse.ShoppingListEvents;
import be.kitchensync.planning.web.ApiException;
import be.kitchensync.planning.web.dto.CreateShoppingItemRequest;
import be.kitchensync.planning.web.dto.MissingItemEntry;
import be.kitchensync.planning.web.dto.PatchShoppingItemRequest;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * Unit-tests voor de boodschappenlijst-CRUD (API.md §5, v0.1.34):
 * validatie, vinken/ontvinken (checkedBy), tenancy-404 en de
 * from-missing-deduplicatie. De DB is gemockt; de SSE-broadcast wordt
 * per mutatie geverifieerd (§11).
 */
@ExtendWith(MockitoExtension.class)
class ShoppingListServiceTest {

    private static final String USER = "u-1";
    private static final String HH = "h-1";
    private static final String OTHER_HH = "h-2";

    @Mock
    ShoppingListRepository repo;

    @Mock
    ShoppingListEvents events;

    ShoppingListService service;

    @BeforeEach
    void setUp() {
        service = new ShoppingListService(repo, events);
        // save geeft het item onveranderd terug (geen DB nodig).
        lenient().when(repo.save(any(ShoppingListItem.class)))
                .thenAnswer(inv -> inv.getArgument(0));
    }

    // ── Validatie (400) ────────────────────────────────────────────────

    @Test
    void createMetAantalZonderEenheidGeeft400() {
        assertThatThrownBy(() -> service.create(USER, HH,
                new CreateShoppingItemRequest("Melk", 2.0, null)))
                .isInstanceOf(ApiException.class)
                .hasFieldOrPropertyWithValue("status", 400)
                .hasFieldOrPropertyWithValue("code", "VALIDATION_ERROR");
        verify(repo, never()).save(any());
    }

    @Test
    void createMetNulOfNegatiefAantalGeeft400() {
        for (double q : new double[]{0.0, -1.0}) {
            assertThatThrownBy(() -> service.create(USER, HH,
                    new CreateShoppingItemRequest("Melk", q, "liter")))
                    .isInstanceOf(ApiException.class)
                    .hasFieldOrPropertyWithValue("status", 400);
        }
        verify(repo, never()).save(any());
    }

    @Test
    void patchMetAantalZonderEenheidGeeft400() {
        ShoppingListItem item = item("i-1", "Melk", 0.0, null, false, null);
        item.setQuantity(2.0); // bestaand aantal, eenheid ontbreekt
        when(repo.existsByIdAndHouseholdId("i-1", HH)).thenReturn(true);
        when(repo.findById("i-1")).thenReturn(java.util.Optional.of(item));

        assertThatThrownBy(() -> service.patch(USER, HH, "i-1",
                new PatchShoppingItemRequest(null, 1.0, " ", null)))
                .isInstanceOf(ApiException.class)
                .hasFieldOrPropertyWithValue("status", 400);
    }

    // ── Create / list ─────────────────────────────────────────────────

    @Test
    void createBewaarEnBroadcasttItemAdded() {
        var req = new CreateShoppingItemRequest("  Melk  ", 2.0, " liter ");
        var dto = service.create(USER, HH, req);

        assertThat(dto.name()).isEqualTo("Melk");        // getrimd
        assertThat(dto.checked()).isFalse();
        assertThat(dto.checkedBy()).isNull();
        assertThat(dto.addedBy()).isEqualTo(USER);

        ArgumentCaptor<ShoppingListItem> saved = ArgumentCaptor.forClass(ShoppingListItem.class);
        verify(repo).save(saved.capture());
        assertThat(saved.getValue().getUnit()).isEqualTo("liter"); // getrimd

        @SuppressWarnings("unchecked")
        ArgumentCaptor<Map<String, Object>> payload = ArgumentCaptor.forClass(Map.class);
        verify(events).broadcast(eq(HH), eq("item-added"), payload.capture());
        assertThat(payload.getValue()).containsKey("item");
    }

    @Test
    void listToontItemsInCreaatVolgorde() {
        when(repo.findByHouseholdIdOrderByCreatedAtAscIdAsc(HH))
                .thenReturn(List.of(item("i-1", "A", null, null, false, null)));
        assertThat(service.list(HH).items()).hasSize(1);
    }

    // ── Patch: vinken / ontvinken ─────────────────────────────────────

    @Test
    void vinkenZetCheckedByEnOntvinkenWistHet() {
        ShoppingListItem item = item("i-1", "Melk", null, null, false, null);
        when(repo.existsByIdAndHouseholdId("i-1", HH)).thenReturn(true);
        when(repo.findById("i-1")).thenReturn(java.util.Optional.of(item));

        var checked = service.patch(USER, HH, "i-1",
                new PatchShoppingItemRequest(null, null, null, true));
        assertThat(checked.checked()).isTrue();
        assertThat(checked.checkedBy()).isEqualTo(USER);

        // Andere gebruiker ontvinkt → checkedBy wordt null.
        var unchecked = service.patch("u-2", HH, "i-1",
                new PatchShoppingItemRequest(null, null, null, false));
        assertThat(unchecked.checked()).isFalse();
        assertThat(unchecked.checkedBy()).isNull();

        verify(events, org.mockito.Mockito.times(2)).broadcast(eq(HH), eq("item-changed"), any());
    }

    @Test
    void patchVanItemBuitenHuishoudenGeeft404() {
        when(repo.existsByIdAndHouseholdId("i-1", OTHER_HH)).thenReturn(false);

        assertThatThrownBy(() -> service.patch(USER, OTHER_HH, "i-1",
                new PatchShoppingItemRequest(null, null, null, true)))
                .isInstanceOf(ApiException.class)
                .hasFieldOrPropertyWithValue("status", 404)
                .hasFieldOrPropertyWithValue("code", "RESOURCE_NOT_FOUND");
        verify(events, never()).broadcast(anyString(), anyString(), any());
    }

    // ── Delete / clear ────────────────────────────────────────────────

    @Test
    void deleteBuitenHuishoudenGeeft404ZonderBroadcast() {
        when(repo.existsByIdAndHouseholdId("i-1", OTHER_HH)).thenReturn(false);

        assertThatThrownBy(() -> service.delete(OTHER_HH, "i-1"))
                .isInstanceOf(ApiException.class)
                .hasFieldOrPropertyWithValue("status", 404);
        verify(repo, never()).delete(any());
        verify(events, never()).broadcast(anyString(), anyString(), any());
    }

    @Test
    void deleteBroadcasttItemRemovedMetNaam() {
        ShoppingListItem item = item("i-1", "Melk", null, null, false, null);
        when(repo.existsByIdAndHouseholdId("i-1", HH)).thenReturn(true);
        when(repo.findById("i-1")).thenReturn(java.util.Optional.of(item));

        service.delete(HH, "i-1");

        verify(repo).delete(item);
        @SuppressWarnings("unchecked")
        ArgumentCaptor<Map<String, Object>> payload = ArgumentCaptor.forClass(Map.class);
        verify(events).broadcast(eq(HH), eq("item-removed"), payload.capture());
        assertThat(payload.getValue()).containsEntry("id", "i-1").containsEntry("name", "Melk");
    }

    @Test
    void clearAllWisEnBroadcasttListCleared() {
        service.clearAll(HH);

        verify(repo).deleteByHouseholdId(HH);
        verify(events).broadcast(eq(HH), eq("list-cleared"), any());
    }

    // ── from-missing: deduplicatie op ongevinke naam ──────────────────

    @Test
    void fromMissingSlaatAlOngevinkteItemsOverEnToegtGevinkteOpnieuw() {
        ShoppingListItem unchecked = item("i-1", "Melk", null, null, false, null);
        ShoppingListItem checked = item("i-2", "Boter", 0.0, null, true, USER);
        checked.setQuantity(0.5);
        when(repo.findByHouseholdIdOrderByCreatedAtAscIdAsc(HH))
                .thenReturn(List.of(unchecked, checked));

        var res = service.addFromMissing(USER, HH, List.of(
                new MissingItemEntry("melk", 1.0, "liter", List.of()),   // case-insensitief → overgeslagen
                new MissingItemEntry("Boter", 0.5, "kg", List.of()),    // al GEVINKT → mag terug
                new MissingItemEntry("Eieren", 6.0, "stuk", List.of()))); // nieuw

        assertThat(res.added()).hasSize(2);
        assertThat(res.skipped()).isEqualTo(1);
        // Per toegevoegd item: één item-added-broadcast.
        verify(events, org.mockito.Mockito.times(2)).broadcast(eq(HH), eq("item-added"), any());
    }

    // ── helper ────────────────────────────────────────────────────────

    private static ShoppingListItem item(String id, String name, Double quantity,
                                         String unit, boolean checked, String checkedBy) {
        ShoppingListItem i = new ShoppingListItem(id, HH, name, quantity, unit, USER);
        i.setChecked(checked);
        if (checkedBy != null) {
            i.setCheckedBy(checkedBy);
        }
        return i;
    }
}
