package be.kitchensync.planning.client;

/** Eén huishoudens-rating op een recept (API.md §4). */
public record Rating(
        String profileId,
        int value
) {
}
