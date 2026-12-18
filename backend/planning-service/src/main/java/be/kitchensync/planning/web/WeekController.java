package be.kitchensync.planning.web;

import be.kitchensync.planning.service.MealService;
import be.kitchensync.planning.web.dto.WeekResponse;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/** Weekoverzicht (API.md §5, v0.1.33). */
@RestController
@RequestMapping("/planning/week")
public class WeekController {

    private final MealService mealService;

    public WeekController(MealService mealService) {
        this.mealService = mealService;
    }

    /**
     * 7 dagen vanaf {@code from} (default = eerstvolgende maandag) met
     * main/dessert per dag, verjaardagen en aanwezigheid.
     */
    @GetMapping
    public WeekResponse week(@RequestHeader("X-User-Id") String userId,
                             @RequestHeader("X-Household-Id") String householdId,
                             @RequestParam(required = false) String from) {
        return mealService.week(userId, householdId,
                from == null || from.isBlank() ? null : MealController.parseDateParam(from));
    }
}
