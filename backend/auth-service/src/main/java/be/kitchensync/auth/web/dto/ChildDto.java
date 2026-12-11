package be.kitchensync.auth.web.dto;

import java.time.LocalDate;
import java.util.List;

/** Kindprofiel (API.md §3 "Kindprofielen") — geen account, geen login. */
public record ChildDto(
        String childId,
        String name,
        LocalDate birthDate,
        List<AllergenDto> allergens,
        String scheduleRef
) {
}
