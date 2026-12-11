package be.kitchensync.auth.domain;

/** Levenscyclus van een uitnodiging (API.md §3 "Uitnodigingsacceptatie"). */
public enum InvitationStatus {
    PENDING,
    ACCEPTED,
    REVOKED
}
