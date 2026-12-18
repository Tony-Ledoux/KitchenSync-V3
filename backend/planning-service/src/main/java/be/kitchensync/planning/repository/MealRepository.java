package be.kitchensync.planning.repository;

import be.kitchensync.planning.domain.Meal;
import be.kitchensync.planning.domain.MealType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

/**
 * Maaltijden. Alle queries zijn per tenant: de service voert
 * {@code householdId} (uit de gateway-header) zelf door.
 */
public interface MealRepository extends JpaRepository<Meal, String> {

    List<Meal> findByHouseholdId(String householdId);

    List<Meal> findByHouseholdIdAndDateBetween(String householdId, LocalDate start, LocalDate end);

    boolean existsByIdAndHouseholdId(String id, String householdId);

    Optional<Meal> findByHouseholdIdAndDateAndType(String householdId, LocalDate date, MealType type);

    boolean existsByHouseholdIdAndDateAndType(String householdId, LocalDate date, MealType type);

    /** Venster-vervanging bij {@code POST /planning/week-menu/apply} (API.md §5). */
    @Modifying
    void deleteByHouseholdIdAndDateBetween(String householdId, LocalDate start, LocalDate end);

    void deleteByHouseholdId(String householdId);
}
