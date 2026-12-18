package be.kitchensync.planning.web;

import be.kitchensync.planning.domain.MealType;
import be.kitchensync.planning.service.MealService;
import be.kitchensync.planning.service.WeekMenuService;
import be.kitchensync.planning.web.dto.CreateMealRequest;
import be.kitchensync.planning.web.dto.MealDto;
import be.kitchensync.planning.web.dto.PatchMealRequest;
import be.kitchensync.planning.web.dto.RankedRecipe;
import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.time.LocalDate;
import java.time.format.DateTimeParseException;
import java.util.List;

/**
 * Maaltijden per dag + de recepten-picker (API.md §5, v0.1.33).
 * Tenancy: tenant-context alleen uit de gateway-headers.
 */
@RestController
@RequestMapping("/planning")
public class MealController {

    private final MealService mealService;
    private final WeekMenuService weekMenuService;

    public MealController(MealService mealService, WeekMenuService weekMenuService) {
        this.mealService = mealService;
        this.weekMenuService = weekMenuService;
    }

    @PostMapping("/meals")
    public MealDto create(@RequestHeader("X-User-Id") String userId,
                          @RequestHeader("X-Household-Id") String householdId,
                          @Valid @RequestBody CreateMealRequest req) {
        return mealService.create(userId, householdId, req.date(),
                req.recipeId(), WeekMenuService.parseType(req.type()));
    }

    @PatchMapping("/meals/{id}")
    public MealDto patch(@RequestHeader("X-User-Id") String userId,
                         @RequestHeader("X-Household-Id") String householdId,
                         @PathVariable String id,
                         @RequestBody PatchMealRequest req) {
        return mealService.patch(userId, householdId, id,
                req == null ? null : req.date(),
                req == null ? null : req.recipeId());
    }

    @DeleteMapping("/meals/{id}")
    public ResponseEntity<Void> delete(@RequestHeader("X-User-Id") String userId,
                                       @RequestHeader("X-Household-Id") String householdId,
                                       @PathVariable String id) {
        mealService.delete(householdId, id);
        return ResponseEntity.noContent().build();
    }

    /**
     * De picker (API.md §5): de veiligheidsgefilterde recepten voor die
     * dag, gerangschikt. {@code type} verplicht; {@code date} = ISO-datum.
     */
    @GetMapping("/suggestions")
    public List<RankedRecipe> suggestions(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @RequestParam String date,
            @RequestParam String type) {
        return weekMenuService.suggestions(userId, householdId,
                parseDateParam(date), WeekMenuService.parseType(type));
    }

    static LocalDate parseDateParam(String raw) {
        if (raw == null || raw.isBlank()) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "De invoer is onvolledig of ongeldig.");
        }
        try {
            return LocalDate.parse(raw.trim());
        } catch (DateTimeParseException e) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "De datum is ongeldig (verwacht: YYYY-MM-DD).");
        }
    }
}
