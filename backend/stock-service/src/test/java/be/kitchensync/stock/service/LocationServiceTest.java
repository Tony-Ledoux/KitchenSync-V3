package be.kitchensync.stock.service;

import be.kitchensync.stock.domain.LocationType;
import be.kitchensync.stock.domain.StorageLocation;
import be.kitchensync.stock.repository.InventoryRepository;
import be.kitchensync.stock.repository.LocationRepository;
import be.kitchensync.stock.web.ApiException;
import be.kitchensync.stock.web.dto.CreateLocationRequest;
import be.kitchensync.stock.web.dto.LocationDto;
import be.kitchensync.stock.web.dto.PatchLocationRequest;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.util.List;
import java.util.Optional;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * Unit-tests voor {@link LocationService} (Mockito): tenancy (buiten-jouw-
 * tenant = 404), 409 bij gebruikte locatie, 409 bij dubbele
 * (naam + fysieke locatie), PATCH-tri-state.
 */
@ExtendWith(MockitoExtension.class)
class LocationServiceTest {

    private static final String HOUSEHOLD = "h-1";
    private static final String OTHER_TENANT = "h-ander";
    private static final String ID = "loc-1";
    private static final String ROOM = "keuken";
    private static final String OTHER_ROOM = "gang";

    @Mock
    LocationRepository locations;
    @Mock
    InventoryRepository inventory;

    LocationService service;

    @BeforeEach
    void setUp() {
        service = new LocationService(locations, inventory);
    }

    private static StorageLocation location(String id, String household, LocationType type,
                                            String name, String room) {
        return new StorageLocation(id, household, type, name, room);
    }

    @Test
    void createReturnsDtoWithHouseholdIdAndRoom() {
        when(locations.save(any(StorageLocation.class))).thenAnswer(inv -> inv.getArgument(0));

        LocationDto dto = service.create(HOUSEHOLD,
                new CreateLocationRequest(LocationType.IJSKAST, "koelkast", ROOM));

        assertThat(dto.householdId()).isEqualTo(HOUSEHOLD);
        assertThat(dto.type()).isEqualTo("IJSKAST");
        assertThat(dto.name()).isEqualTo("koelkast");
        assertThat(dto.physicalLocation()).isEqualTo(ROOM);
    }

    @Test
    void createDuplicateNameAndRoomThrows409() {
        when(locations.existsByHouseholdIdAndNameIgnoreCaseAndPhysicalLocationIgnoreCase(
                HOUSEHOLD, "koelkast", ROOM)).thenReturn(true);

        assertThatThrownBy(() -> service.create(HOUSEHOLD,
                new CreateLocationRequest(LocationType.IJSKAST, "koelkast", ROOM)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> {
                    ApiException api = (ApiException) ex;
                    assertThat(api.getStatus()).isEqualTo(409);
                    assertThat(api.getCode()).isEqualTo("CONFLICT");
                    assertThat(api.getMessage()).contains("koelkast");
                    assertThat(api.getMessage()).contains(ROOM);
                });

        verify(locations, never()).save(any());
    }

    @Test
    void createSameNameDifferentRoomIsAllowed() {
        // Zelfde naam, andere ruimte → mag (v0.1.19: naam mag over ruimtes herhaald worden).
        when(locations.existsByHouseholdIdAndNameIgnoreCaseAndPhysicalLocationIgnoreCase(
                HOUSEHOLD, "koelkast", OTHER_ROOM)).thenReturn(false);
        when(locations.save(any(StorageLocation.class))).thenAnswer(inv -> inv.getArgument(0));

        LocationDto dto = service.create(HOUSEHOLD,
                new CreateLocationRequest(LocationType.IJSKAST, "koelkast", OTHER_ROOM));

        assertThat(dto.physicalLocation()).isEqualTo(OTHER_ROOM);
    }

    @Test
    void patchUpdatesOnlyGivenFields() {
        StorageLocation location = location(ID, HOUSEHOLD, LocationType.KAST, "Voorraadkast", ROOM);
        when(locations.findById(ID)).thenReturn(Optional.of(location));

        // Alleen name meegegeven → type én ruimte ongewijzigd.
        LocationDto dto = service.patch(HOUSEHOLD, ID, new PatchLocationRequest("Pantry", null, null));

        assertThat(dto.name()).isEqualTo("Pantry");
        assertThat(dto.type()).isEqualTo("KAST");
        assertThat(dto.physicalLocation()).isEqualTo(ROOM);
    }

    @Test
    void patchUnknownLocationThrows404() {
        when(locations.findById(ID)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> service.patch(HOUSEHOLD, ID, new PatchLocationRequest("x", null, null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> {
                    ApiException api = (ApiException) ex;
                    assertThat(api.getStatus()).isEqualTo(404);
                    assertThat(api.getCode()).isEqualTo("RESOURCE_NOT_FOUND");
                });
    }

    @Test
    void patchLocationOfOtherTenantThrows404() {
        // De locatie bestaat, maar hoort bij een ander huishouden → 404 (anti-lek).
        StorageLocation other = location(ID, OTHER_TENANT, LocationType.KAST, "Hun kast", ROOM);
        when(locations.findById(ID)).thenReturn(Optional.of(other));

        assertThatThrownBy(() -> service.patch(HOUSEHOLD, ID, new PatchLocationRequest("x", null, null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> assertThat(((ApiException) ex).getStatus()).isEqualTo(404));
    }

    @Test
    void patchToDuplicateNameAndRoomThrows409() {
        // Item zelf op "koelkast"/keuken; verplaatsen naar "vriezer"/keuken,
        // maar die staat er al → 409 (de AndIdNot-check moet de bestaande treffen).
        StorageLocation location = location(ID, HOUSEHOLD, LocationType.IJSKAST, "koelkast", ROOM);
        when(locations.findById(ID)).thenReturn(Optional.of(location));
        when(locations.existsByHouseholdIdAndNameIgnoreCaseAndPhysicalLocationIgnoreCaseAndIdNot(
                HOUSEHOLD, "vriezer", ROOM, ID)).thenReturn(true);

        assertThatThrownBy(() -> service.patch(HOUSEHOLD, ID,
                new PatchLocationRequest("vriezer", LocationType.DIEPVRIEZER, null)))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> {
                    ApiException api = (ApiException) ex;
                    assertThat(api.getStatus()).isEqualTo(409);
                    assertThat(api.getCode()).isEqualTo("CONFLICT");
                });
    }

    @Test
    void deleteLocationWithInventoryThrows409() {
        StorageLocation location = location(ID, HOUSEHOLD, LocationType.IJSKAST, "IJskast", ROOM);
        when(locations.findById(ID)).thenReturn(Optional.of(location));
        when(inventory.existsByHouseholdIdAndLocationId(HOUSEHOLD, ID)).thenReturn(true);

        assertThatThrownBy(() -> service.delete(HOUSEHOLD, ID))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> {
                    ApiException api = (ApiException) ex;
                    assertThat(api.getStatus()).isEqualTo(409);
                    assertThat(api.getCode()).isEqualTo("CONFLICT");
                    assertThat(api.getMessage()).contains("voorraad");
                });

        verify(locations, never()).delete(any());
    }

    @Test
    void deleteEmptyLocationSucceeds() {
        StorageLocation location = location(ID, HOUSEHOLD, LocationType.KAST, "Kast", ROOM);
        when(locations.findById(ID)).thenReturn(Optional.of(location));
        when(inventory.existsByHouseholdIdAndLocationId(HOUSEHOLD, ID)).thenReturn(false);

        service.delete(HOUSEHOLD, ID);

        verify(locations).delete(location);
    }

    @Test
    void listMapsOnlyOwnTenantsLocations() {
        StorageLocation own = location("loc-a", HOUSEHOLD, LocationType.KAST, "A", ROOM);
        when(locations.findByHouseholdIdOrderByPhysicalLocationAscNameAsc(HOUSEHOLD))
                .thenReturn(List.of(own));

        assertThat(service.list(HOUSEHOLD)).hasSize(1);
    }
}
