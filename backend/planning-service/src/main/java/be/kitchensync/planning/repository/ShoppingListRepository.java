package be.kitchensync.planning.repository;

import be.kitchensync.planning.domain.ShoppingListItem;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;

/**
 * Boodschappenlijst-items (API.md §5, v0.1.34). Alle queries zijn per
 * tenant: de service voert {@code householdId} (uit de gateway-header)
 * zelf door.
 */
public interface ShoppingListRepository extends JpaRepository<ShoppingListItem, String> {

    List<ShoppingListItem> findByHouseholdIdOrderByCreatedAtAscIdAsc(String householdId);

    boolean existsByIdAndHouseholdId(String id, String householdId);

    void deleteByHouseholdId(String householdId);
}
