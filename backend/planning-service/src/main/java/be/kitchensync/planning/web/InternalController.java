package be.kitchensync.planning.web;

import be.kitchensync.planning.repository.DayPresenceRepository;
import be.kitchensync.planning.repository.MealRepository;
import be.kitchensync.planning.repository.ShoppingListRepository;
import be.kitchensync.planning.service.WeekMenuService;
import be.kitchensync.planning.web.dto.GenerateWeekMenuRequest;
import be.kitchensync.planning.web.dto.InternalMenuResponse;
import org.springframework.http.ResponseEntity;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * Interne endpoints (API.md §5, v0.1.33) — alleen bereikbaar op het
 * interne netwerk; de gateway kent alleen {@code /planning/**}, dus
 * {@code /internal/**} komt nooit via de gateway binnen.
 */
@RestController
@RequestMapping("/internal")
public class InternalController {

    private final WeekMenuService weekMenuService;
    private final MealRepository meals;
    private final DayPresenceRepository presence;
    private final ShoppingListRepository shopping;

    public InternalController(WeekMenuService weekMenuService,
                              MealRepository meals,
                              DayPresenceRepository presence,
                              ShoppingListRepository shopping) {
        this.weekMenuService = weekMenuService;
        this.meals = meals;
        this.presence = presence;
        this.shopping = shopping;
    }

    /**
     * (door de ai-service) Zelfde deterministische motor, maar retour =
     * per-dag kandidatenlijsten (veilig + gescored, hoogste eerst) zodat
     * de LLM uitsluitend onder de veilige opties kiest.
     */
    @PostMapping("/week-menu")
    public InternalMenuResponse weekMenu(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @RequestBody(required = false) GenerateWeekMenuRequest req) {
        return weekMenuService.internalMenu(userId, householdId,
                req == null ? null : req.from());
    }

    /**
     * (door de auth-service) Cascade bij {@code DELETE /auth/households/{id}}:
     * maaltijden, aanwezigheid én de boodschappenlijst (v0.1.34).
     */
    @DeleteMapping("/households/{householdId}")
    @Transactional
    public ResponseEntity<Void> deleteHousehold(@PathVariable String householdId,
                                                @RequestHeader("X-User-Id") String userId) {
        meals.deleteByHouseholdId(householdId);
        presence.deleteByHouseholdId(householdId);
        shopping.deleteByHouseholdId(householdId);
        return ResponseEntity.noContent().build();
    }
}
