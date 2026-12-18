package be.kitchensync.planning.repository;

import be.kitchensync.planning.domain.DayPresence;
import org.springframework.data.jpa.repository.JpaRepository;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

/**
 * Aanwezigheid per dag (API.md §5, v0.1.33).
 */
public interface DayPresenceRepository extends JpaRepository<DayPresence, DayPresence.DayPresenceKey> {

    Optional<DayPresence> findByHouseholdIdAndDate(String householdId, LocalDate date);

    List<DayPresence> findByHouseholdIdAndDateBetween(String householdId, LocalDate start, LocalDate end);

    void deleteByHouseholdId(String householdId);
}
