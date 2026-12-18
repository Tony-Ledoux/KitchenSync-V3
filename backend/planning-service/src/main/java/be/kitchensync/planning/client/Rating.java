package be.kitchensync.planning.client;

import java.util.List;

/** Eén huishoudens-rating op een recept (API.md §4). */
public record Rating(
        String profileId,
        int value
) {
}
