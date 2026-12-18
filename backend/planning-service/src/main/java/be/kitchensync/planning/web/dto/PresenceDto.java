package be.kitchensync.planning.web.dto;

import java.time.LocalDate;
import java.util.List;

/**
 * Aanwezigheid van één dag (API.md §5): {@code absent} = alleen expliciet
 * afwezig (leeg = iedereen aanwezig).
 */
public record PresenceDto(
        LocalDate date,
        List<String> absent
) {
}
