package be.kitchensync.planning.web.dto;

import java.util.List;

/**
 * Eén ontbrekend ingrediënt (API.md §5 Missing-items, v0.1.34):
 * het tekort (recept-hoeveelheid − voorraad) als boodschappenitem.
 *
 * <p>{@code avoidedBy} = de profiel-ids (leden én kinderen) die dit
 * product vermijden ({@code avoidProducts}) — leeg als niemand het
 * vermijdt; de app toont dat als waarschuwing.
 */
public record MissingItemEntry(
        String name,
        double quantity,
        String unit,
        List<String> avoidedBy
) {
}
