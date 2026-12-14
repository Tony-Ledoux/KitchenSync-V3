package be.kitchensync.stock.repository;

import be.kitchensync.stock.domain.StorageLocation;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;

/**
 * Opslaglocaties. Alle queries zijn per tenant: de service voert
 * {@code householdId} (uit de gateway-header) zelf door.
 */
public interface LocationRepository extends JpaRepository<StorageLocation, String> {

    List<StorageLocation> findByHouseholdIdOrderByPhysicalLocationAscNameAsc(String householdId);

    boolean existsByIdAndHouseholdId(String id, String householdId);

    /**
     * Unieke-identiteit (v0.1.19): dezelfde <b>naam</b> in dezelfde <b>fysieke
     * locatie</b> mag per huishouden maar één keer (case-insensitief).
     *
     * <p>Expliciete {@code lower()} (niet de afgeleide {@code IgnoreCase}-vorm):
     * die is bij meerdere voorwaarden + {@code AndIdNot} niet betrouwbaar
     * genoeg; dit toetst exact op een case-insensitive match.
     */
    @Query("select count(l) > 0 from StorageLocation l " +
            "where l.householdId = :householdId " +
            "and lower(l.name) = lower(:name) " +
            "and lower(l.physicalLocation) = lower(:physicalLocation)")
    boolean existsByHouseholdIdAndNameIgnoreCaseAndPhysicalLocationIgnoreCase(
            @Param("householdId") String householdId,
            @Param("name") String name,
            @Param("physicalLocation") String physicalLocation);

    /** Zelfde check bij {@code PATCH}; het item dat zelf wordt gewijzigd ({@code id}) telt niet mee. */
    @Query("select count(l) > 0 from StorageLocation l " +
            "where l.householdId = :householdId " +
            "and lower(l.name) = lower(:name) " +
            "and lower(l.physicalLocation) = lower(:physicalLocation) " +
            "and l.id <> :id")
    boolean existsByHouseholdIdAndNameIgnoreCaseAndPhysicalLocationIgnoreCaseAndIdNot(
            @Param("householdId") String householdId,
            @Param("name") String name,
            @Param("physicalLocation") String physicalLocation,
            @Param("id") String id);

    void deleteAllByHouseholdId(String householdId);
}
