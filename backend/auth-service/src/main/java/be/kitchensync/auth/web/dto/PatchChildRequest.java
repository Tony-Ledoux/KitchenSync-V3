package be.kitchensync.auth.web.dto;

import java.time.LocalDate;
import java.util.List;

/**
 * Body van {@code PATCH /auth/households/{id}/children/{childId}} (API.md §3):
 * alleen meegestuurde velden worden bijgewerkt.
 *
 * <p>{@code avoidProducts} (v0.1.22) tri-state: {@code null} = ongewijzigd,
 * {@code []} = wissen — zelfde conventie als {@code allergens} en als
 * {@code User.avoidProducts} (v0.1.16).
 */
public record PatchChildRequest(
        String name,
        LocalDate birthDate,
        List<String> allergens,
        List<String> avoidProducts,
        String scheduleRef
) {
}
