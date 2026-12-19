package be.kitchensync.stock.web.dto;

import be.kitchensync.stock.domain.DiscardLog;
import be.kitchensync.stock.domain.DiscardReason;

import java.time.Instant;
import java.util.List;

/**
 * Cumulatieve tellers weggegooid & verlopen voor het Home-dashboard
 * (API.md §6, v0.1.35: {@code DiscardStats}).
 *
 * <p>Drie vaste vensters met de zelfde structuur: {@code week}
 * (laatste 7 dagen), {@code month} (laatste 30 dagen) en {@code year}
 * (laatste 365 dagen) — per venster het aantal <b>verlopen</b>
 * ({@code EXPIRED}) en <b>weggegooide</b> ({@code DISCARDED}) items.
 * Een item telt 1, ongeacht de hoeveelheid; "gebruikt tijdens het koken"
 * ({@code consume}) telt níét mee.
 */
public record DiscardStatsDto(Period week, Period month, Period year) {

    /** Eén venster: verlopen vs. weggegooid. */
    public record Period(long expired, long discarded) {
        public long total() {
            return expired + discarded;
        }
    }

    /** [logs] = alle logs van het huishouden sinds het begin van het grootste venster. */
    public static DiscardStatsDto from(List<DiscardLog> logs) {
        Instant now = Instant.now();
        return new DiscardStatsDto(
                count(logs, now, 7),
                count(logs, now, 30),
                count(logs, now, 365));
    }

    private static Period count(List<DiscardLog> logs, Instant now, int days) {
        Instant after = now.minusSeconds(days * 24L * 3600L);
        long expired = 0;
        long discarded = 0;
        for (DiscardLog log : logs) {
            if (log.getDiscardedAt().isBefore(after)) {
                continue;
            }
            if (log.getReason() == DiscardReason.EXPIRED) {
                expired++;
            } else {
                discarded++;
            }
        }
        return new Period(expired, discarded);
    }
}
