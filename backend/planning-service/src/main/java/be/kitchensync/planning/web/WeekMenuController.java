package be.kitchensync.planning.web;

import be.kitchensync.planning.service.WeekMenuService;
import be.kitchensync.planning.web.dto.ApplyWeekMenuRequest;
import be.kitchensync.planning.web.dto.ApplyWeekMenuResponse;
import be.kitchensync.planning.web.dto.GenerateWeekMenuRequest;
import be.kitchensync.planning.web.dto.WeekMenuProposal;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * Weekmenu genereren + toepassen (API.md §5, v0.1.33) — de
 * deterministische motor; de AI-variant zit in de ai-service
 * (API.md §8) en roept deze service intern aan.
 */
@RestController
@RequestMapping("/planning/week-menu")
public class WeekMenuController {

    private final WeekMenuService weekMenuService;

    public WeekMenuController(WeekMenuService weekMenuService) {
        this.weekMenuService = weekMenuService;
    }

    /** Weekmenu genereren (niet opgeslagen). */
    @PostMapping
    public WeekMenuProposal generate(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @RequestBody(required = false) GenerateWeekMenuRequest req) {
        return weekMenuService.propose(userId, householdId,
                req == null ? null : req.from());
    }

    /** Het voorstel opslaan: het 7-daags venster atoom vervangen. */
    @PostMapping("/apply")
    public ApplyWeekMenuResponse apply(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @Valid @RequestBody ApplyWeekMenuRequest req) {
        return weekMenuService.apply(userId, householdId, req.from(), req.days());
    }
}
