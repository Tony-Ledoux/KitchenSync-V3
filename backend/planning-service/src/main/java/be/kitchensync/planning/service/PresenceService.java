package be.kitchensync.planning.service;

import be.kitchensync.planning.client.AuthClient;
import be.kitchensync.planning.client.ProfileView;
import be.kitchensync.planning.domain.DayPresence;
import be.kitchensync.planning.repository.DayPresenceRepository;
import be.kitchensync.planning.web.ApiException;
import be.kitchensync.planning.web.dto.PresenceDto;
import org.springframework.stereotype.Service;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;
import java.util.stream.Collectors;

/**
 * Aanwezigheid per dag (API.md §5, v0.1.33): onthoudt alleen de
 * <b>afwezige</b> profielen — géén rij = iedereen aanwezig (default).
 * De lijst is een volledige vervanging per {@code PATCH}.
 */
@Service
public class PresenceService {

    private final DayPresenceRepository presence;
    private final AuthClient auth;

    public PresenceService(DayPresenceRepository presence, AuthClient auth) {
        this.presence = presence;
        this.auth = auth;
    }

    /**
     * {@code GET /planning/presence?from=&to=}: per dag in het venster
     * {@code {date, absent: [...]}} (leeg = iedereen aanwezig).
     */
    public List<PresenceDto> window(String userId, String householdId,
                                    LocalDate from, LocalDate to) {
        if (from == null || to == null || to.isBefore(from)) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "De invoer is onvolledig of ongeldig (venster moet geldig zijn: from ≤ to).");
        }
        List<PresenceDto> out = new ArrayList<>();
        for (LocalDate d = from; !d.isAfter(to); d = d.plusDays(1)) {
            List<String> absent = presence.findByHouseholdIdAndDate(householdId, d)
                    .map(DayPresence::getAbsentProfileIds)
                    .orElse(List.of());
            out.add(new PresenceDto(d, List.copyOf(absent)));
        }
        return out;
    }

    /**
     * {@code PATCH /planning/presence/{date}}: volledige vervanging van
     * de afwezig-lijst voor die dag. Ieder id moet lid óf kind van dit
     * huishouden zijn (auth-service) — anders 404.
     */
    public PresenceDto patch(String userId, String householdId, LocalDate date,
                             List<String> absentProfileIds) {
        if (date == null) {
            throw new ApiException(400, "VALIDATION_ERROR", "De invoer is onvolledig of ongeldig.");
        }
        List<ProfileView> profiles = auth.profiles(userId, householdId);
        Set<String> validIds = profiles.stream()
                .map(ProfileView::profileId)
                .collect(Collectors.toSet());

        List<String> clean = new ArrayList<>();
        Set<String> seen = new LinkedHashSet<>();
        for (String id : absentProfileIds == null ? List.<String>of() : absentProfileIds) {
            if (id == null || id.isBlank()) {
                continue;
            }
            if (!validIds.contains(id)) {
                throw new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Dat profiel is geen lid of kind van dit huishouden.");
            }
            if (seen.add(id)) {
                clean.add(id);
            }
        }

        DayPresence row = presence.findByHouseholdIdAndDate(householdId, date)
                .orElseGet(() -> new DayPresence(householdId, date, List.of()));
        row.setAbsentProfileIds(clean);
        presence.save(row);
        return new PresenceDto(date, List.copyOf(clean));
    }
}
