package be.kitchensync.planning.client;

import java.time.LocalDate;
import java.util.Set;

/**
 * Eén profiel (lid óf kind) voor de planning (API.md §3, §5):
 * {@code profileId} = userId óf childId; allergenen als EU-14-slugs,
 * {@code avoidProductIds} als productcatalogus-ids.
 */
public record ProfileView(
        String profileId,
        String name,
        LocalDate birthDate,
        Set<String> allergens,
        Set<String> avoidProductIds
) {
}
