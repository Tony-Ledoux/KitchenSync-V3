package be.kitchensync.planning.service;

import be.kitchensync.planning.client.ProfileView;
import be.kitchensync.planning.client.Rating;

import java.util.Collection;
import java.util.List;
import java.util.Set;

/**
 * Scoring van het weekmenu (API.md §5, v0.1.33, stap 3):
 * {@code score} = gewogen gemiddelde van de recept-ratings van de
 * <b>aanwezige</b> profielen die dag. Een profiel zonder rating telt
 * <b>niet</b> mee (neutraal — trekt niet omlaag). De <b>jarige</b> van de
 * dag (profiel met birthDate-maand/dag = die dag, <b>aanwezig</b>) weegt
 * ×{@code birthdayWeight} (config {@code planning.birthday-weight},
 * default 2). Geen enkele aanwezige heeft gerateerd → {@code null}.
 */
public class MenuScoringService {

    private final int birthdayWeight;

    public MenuScoringService(int birthdayWeight) {
        this.birthdayWeight = Math.max(1, birthdayWeight);
    }

    /**
     * @param ratings          alle ratings van dit huishouden op het recept
     * @param presentProfiles  de aanwezige profielen van die dag
     * @param birthdayPresent  de profiel-ids die jarig <b>en aanwezig</b> zijn
     */
    public Double score(List<Rating> ratings,
                        Collection<ProfileView> presentProfiles,
                        Set<String> birthdayPresent) {
        double numerator = 0;
        double denominator = 0;
        for (Rating r : ratings) {
            ProfileView profile = find(presentProfiles, r.profileId());
            if (profile == null) {
                continue; // afwezig óf buiten het huishouden: telt niet mee
            }
            int weight = birthdayPresent.contains(r.profileId()) ? birthdayWeight : 1;
            numerator += weight * r.value();
            denominator += weight;
        }
        if (denominator == 0) {
            return null;
        }
        return round1(numerator / denominator);
    }

    private static ProfileView find(Collection<ProfileView> profiles, String profileId) {
        for (ProfileView p : profiles) {
            if (p.profileId().equals(profileId)) {
                return p;
            }
        }
        return null;
    }

    /** 1 decimaal (zelfde conventie als recipe-service's rating-gemiddelde). */
    private static double round1(double v) {
        return Math.round(v * 10.0) / 10.0;
    }
}
