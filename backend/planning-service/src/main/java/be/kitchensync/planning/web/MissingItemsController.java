package be.kitchensync.planning.web;

import be.kitchensync.planning.service.MissingItemsService;
import be.kitchensync.planning.web.dto.MissingItemsResponse;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.time.LocalDate;

/**
 * Missing-items preview (API.md §5, v0.1.34): "ontbreekt er iets voor de
 * geplande week?" — alleen berekenen, níét toevoegen (dat doet
 * {@code POST /planning/shoppinglist/from-missing}).
 *
 * <p>Onbereikbare context (stock/recipe) → {@code 200} met
 * {@code unavailable: true}, zodat de app een hint toont in plaats van
 * "niets ontbreekt" (502-equivalent per contract; een echte 404
 * anti-lek gaat wél door).
 */
@RestController
@RequestMapping("/planning/missing-items")
public class MissingItemsController {

    private final MissingItemsService missingItems;

    public MissingItemsController(MissingItemsService missingItems) {
        this.missingItems = missingItems;
    }

    /**
     * De tekorten over het 7-daags venster {@code [from … from+6]}
     * (default {@code from} = eerstvolgende maandag).
     */
    @GetMapping
    public MissingItemsResponse missingItems(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @RequestParam(value = "from", required = false) LocalDate from) {
        return missingItems.compute(userId, householdId, from, false);
    }
}
