package be.kitchensync.stock.domain;

/**
 * Waarom een voorraaditem is verwijderd (API.md §6, v0.1.35:
 * {@code DiscardReason}).
 *
 * <p>Automatische classificatie door de server bij
 * {@code DELETE /stock/inventory/{id}}: de vervaldatum ligt vóór de dag
 * van verwijdering → {@code EXPIRED} (verlopen); anders →
 * {@code DISCARDED} (weggegooid).
 *
 * <p>"Gebruikt tijdens het koken" ({@code consume}) is géén afval en
 * wordt <b>nooit</b> gelogd.
 */
public enum DiscardReason {
    EXPIRED,
    DISCARDED
}
