package be.kitchensync.auth.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import jakarta.persistence.UniqueConstraint;

import java.time.Instant;

/**
 * Eénmalige wachtwoord-reset (API.md §3 "Wachtwoord vergeten", v0.1.4 + v0.1.8).
 *
 * <p>Drie secrets leven per record, allemaal in de DB als **SHA-256-hash**:
 * de link-{@code token} (deep link/QR), de 6-cijferige {@code code}
 * (v0.1.8, mens-invoerbaar) en de gemitte {@code confirmToken} (v0.1.8,
 * de high-entropy token die de app krijgt na een geslaagde code-check).
 * De plaintext leeft alleen in de e-mail (code + link) en tijdelijk in het
 * geheugen — zelfde principe als {@link RefreshSession}: een gelekte DB
 * lekt geen bruikbare reset-machtingen.
 *
 * <p>Levenscyclus: actief tot {@code usedAt} (éénmalig) of {@code expiresAt}
 * (TTL 1 uur). Een nieuw request van dezelfde user vervangt het oude record —
 * er is dus maximaal één actief record per user. De code en de gemitte
 * token sluiten op dezelfde {@code usedAt}/{@code expiresAt}: één record,
 * éénmalig.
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

    /**
     * SHA-256 van de 6-cijferige code uit dezelfde reset-e-mail (v0.1.8).
     * {@code null} op rijen die vóór v0.1.8 werden aangemaakt.
     */
    @Column(name = "code_hash", unique = true, length = 64)
    private String codeHash;

    /**
     * SHA-256 van de gemitte high-entropy token (v0.1.8): de app ontvangt de
     * plaintext na een geslaagde code-check en gebruikt die voor confirm.
     * {@code null} zolang geen code-check geslaagd is (link/QR-flow).
     */
    @Column(name = "confirm_token_hash", unique = true, length = 64)
    private String confirmTokenHash;

    @Column(nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    @Column(name = "expires_at", nullable = false)
    private Instant expiresAt;

    /** Non-null ⇒ de reset is al afgerond (éénmalig). */
    @Column
    private Instant usedAt;

    protected PasswordResetToken() {
    }

    public PasswordResetToken(String id, String userId, String tokenHash,
                              String codeHash, Instant expiresAt) {
        this.id = id;
        this.userId = userId;
        this.tokenHash = tokenHash;
        this.codeHash = codeHash;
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

    public String getCodeHash() {
        return codeHash;
    }

    public String getConfirmTokenHash() {
        return confirmTokenHash;
    }

    public void setConfirmTokenHash(String confirmTokenHash) {
        this.confirmTokenHash = confirmTokenHash;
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
