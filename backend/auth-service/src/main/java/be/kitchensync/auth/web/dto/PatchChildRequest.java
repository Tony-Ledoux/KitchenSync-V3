package be.kitchensync.auth.web.dto;

import java.time.LocalDate;
import java.util.List;

/**
 * Body van {@code PATCH /auth/households/{id}/children/{childId}} (API.md §3):
 * alleen meegestuurde velden worden bijgewerkt.
 */
public record PatchChildRequest(
        String name,
        LocalDate birthDate,
        List<AllergenDto> allergens,
        String scheduleRef
) {
}
