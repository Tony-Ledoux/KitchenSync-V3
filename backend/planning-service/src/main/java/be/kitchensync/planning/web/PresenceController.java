package be.kitchensync.planning.web;

import be.kitchensync.planning.service.PresenceService;
import be.kitchensync.planning.web.dto.PatchPresenceRequest;
import be.kitchensync.planning.web.dto.PresenceDto;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.time.LocalDate;
import java.util.List;

/** Aanwezigheid per dag (API.md §5, v0.1.33). */
@RestController
@RequestMapping("/planning/presence")
public class PresenceController {

    private final PresenceService presenceService;

    public PresenceController(PresenceService presenceService) {
        this.presenceService = presenceService;
    }

    /** Per dag in het venster: {@code {date, absent: [...]}}. */
    @org.springframework.web.bind.annotation.GetMapping
    public List<PresenceDto> window(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @RequestParam String from,
            @RequestParam String to) {
        return presenceService.window(userId, householdId,
                MealController.parseDateParam(from),
                MealController.parseDateParam(to));
    }

    /** Volledige vervanging van de afwezig-lijst voor die dag. */
    @PatchMapping("/{date}")
    public PresenceDto patch(@RequestHeader("X-User-Id") String userId,
                             @RequestHeader("X-Household-Id") String householdId,
                             @PathVariable String date,
                             @Valid @RequestBody PatchPresenceRequest req) {
        return presenceService.patch(userId, householdId,
                MealController.parseDateParam(date),
                req == null ? null : req.absentProfileIds());
    }
}
