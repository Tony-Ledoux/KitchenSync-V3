package be.kitchensync.planning.web.dto;

import java.util.List;

/**
 * {@code PATCH /planning/presence/{date}} (API.md §5): <b>volledige
 * vervanging</b> van de afwezig-lijst voor die dag ({@code []} =
 * iedereen aanwezig).
 */
public record PatchPresenceRequest(
        List<String> absentProfileIds
) {
}
