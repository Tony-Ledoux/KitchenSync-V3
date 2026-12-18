package be.kitchensync.planning.service;

import be.kitchensync.planning.client.ProfileView;
import be.kitchensync.planning.client.Rating;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.util.List;
import java.util.Set;

import static org.assertj.core.api.Assertions.assertThat;

/** Scoring: gewogen rating-gemiddelde, verjaardag-×2 (API.md §5, v0.1.33). */
class MenuScoringServiceTest {

    private final MenuScoringService scoring = new MenuScoringService(2);

    private static ProfileView profile(String id) {
        return new ProfileView(id, "N", LocalDate.of(1990, 1, 1), Set.of(), Set.of());
    }

    private static Rating rating(String profileId, int value) {
        return new Rating(profileId, value);
    }

    @Test
    void gewogenGemiddeldeVanAanwezigen() {
        // (1 + 5) / 2 = 3.0
        assertThat(scoring.score(
                List.of(rating("u-1", 1), rating("u-2", 5)),
                List.of(profile("u-1"), profile("u-2")), Set.of()))
                .isEqualTo(3.0);
    }

    @Test
    void profielZonderRatingTeltNietMee() {
        // c-1 is aanwezig maar heeft niet gerateerd → (1 + 5) / 2 = 3.0, niet (1+5+?)/3.
        assertThat(scoring.score(
                List.of(rating("u-1", 1), rating("u-2", 5)),
                List.of(profile("u-1"), profile("u-2"), profile("c-1")), Set.of()))
                .isEqualTo(3.0);
    }

    @Test
    void ratingVanAfwezigeTeltNietMee() {
        // Finn (afwezig) rateert 5, maar telt niet mee → alleen (1 + 5)/2 = 3.0.
        assertThat(scoring.score(
                List.of(rating("u-1", 1), rating("u-2", 5), rating("c-1", 5)),
                List.of(profile("u-1"), profile("u-2")), Set.of()))
                .isEqualTo(3.0);
    }

    @Test
    void jarigeWeegtDubbel() {
        // u-1 jarig: (2×1 + 1×5) / 3 = 7/3 ≈ 2.3
        assertThat(scoring.score(
                List.of(rating("u-1", 1), rating("u-2", 5)),
                List.of(profile("u-1"), profile("u-2")), Set.of("u-1")))
                .isEqualTo(2.3);
    }

    @Test
    void jarigeDieAfwezigIsWeegtNietDubbel() {
        // u-1 jarig MAAR afwezig → gewone weging (5)/1 = 5.0.
        assertThat(scoring.score(
                List.of(rating("u-1", 1), rating("u-2", 5)),
                List.of(profile("u-2")), Set.of()))
                .isEqualTo(5.0);
    }

    @Test
    void geenRatingVanAanwezigeIsNull() {
        assertThat(scoring.score(
                List.of(rating("c-1", 5)),
                List.of(profile("u-1"), profile("u-2")), Set.of()))
                .isNull();
        assertThat(scoring.score(List.of(),
                List.of(profile("u-1")), Set.of()))
                .isNull();
    }

    @Test
    void ratingRondtEénDecimaal() {
        // (1 + 2) / 3 = 1.0 — en (1 + 2 + 2) / 3 = 1.666… → 1.7
        assertThat(scoring.score(
                List.of(rating("u-1", 1), rating("u-2", 2), rating("u-3", 2)),
                List.of(profile("u-1"), profile("u-2"), profile("u-3")), Set.of()))
                .isEqualTo(1.7);
    }
}
