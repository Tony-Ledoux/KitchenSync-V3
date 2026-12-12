package be.kitchensync.auth.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import jakarta.persistence.UniqueConstraint;

import java.time.Instant;

/**
 * Eénmalige wachtwoord-reset-link (API.md §3 "Wachtwoord vergeten", v0.1.4).
 *
 * <p>De plaintext-token leeft alleen in de e-mail (en tijdelijk in het
 * geheugen tijdens het aanmaken). In de DB bewaren we de **SHA-256-hash** —
 * zelfde principe als {@link RefreshSession}: een gelekte DB-lekt geen
 * bruikbare reset-links.
 *
 * <p>Levenscyclus: actief tot {@code usedAt} (éénmalig) of {@code expiresAt}
 * (TTL 1 uur). Een nieuw request van dezelfde user vervangt het oude token —
 * er is dus maximaal één actief token per user.
 */
@Entity
@Table(name = "password_reset_tokens",
        uniqueConstraints = @UniqueConstraint(columnNames = "token_hash"))
public class PasswordResetToken {

    @Id
    @Column(length = 36)
    private String id;

    @Column(name = "user_id", nullable = false, length = 36)
    private String userId;

    @Column(name = "token_hash", nullable = false, unique = true, length = 64)
    private String tokenHash;

    @Column(nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    @Column(name = "expires_at", nullable = false)
    private Instant expiresAt;

    /** Non-null ⇒ de link is al gebruikt (éénmalig). */
    @Column
    private Instant usedAt;

    protected PasswordResetToken() {
    }

    public PasswordResetToken(String id, String userId, String tokenHash, Instant expiresAt) {
        this.id = id;
        this.userId = userId;
        this.tokenHash = tokenHash;
        this.expiresAt = expiresAt;
    }

    public String getId() {
        return id;
    }

    public String getUserId() {
        return userId;
    }

    public String getTokenHash() {
        return tokenHash;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }

    public Instant getExpiresAt() {
        return expiresAt;
    }

    public Instant getUsedAt() {
        return usedAt;
    }

    public void markUsed(Instant when) {
        this.usedAt = when;
    }

    public boolean isExpired() {
        return expiresAt.isBefore(Instant.now());
    }

    public boolean isUsed() {
        return usedAt != null;
    }
}
