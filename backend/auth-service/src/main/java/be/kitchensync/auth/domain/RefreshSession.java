package be.kitchensync.auth.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Index;
import jakarta.persistence.Table;
import lombok.Getter;
import lombok.Setter;

import java.time.Instant;

/**
 * Roterende refresh-sessie (API.md §2.1): per login/switch één rij,
 * opgeslagen als **SHA-256-hash** van de 256-bit opaque token.
 *
 * <p>{@code replacedAt != null} ⇒ deze token is al geroteerd. Presentatie
 * van een zo'n al-roterede token = **reuse** ⇒ alle sessies van die
 * user+huishouden worden ingetrokken (401 SESSION_COMPROMISED).
 */
@Entity
@Getter
@Setter
@Table(name = "refresh_sessions",
        indexes = @Index(name = "idx_refresh_session_user_household", columnList = "user_id, household_id"))
public class RefreshSession {

    @Id
    @Column(length = 36)
    private String id;

    @Column(name = "user_id", nullable = false, length = 36)
    private String userId;

    /** {@code null} = setup-sessie (user zonder actief huishouden; API.md §2.1). */
    @Column(name = "household_id", length = 36)
    private String householdId;

    @Column(name = "token_hash", nullable = false, unique = true, length = 64)
    private String tokenHash;

    @Column(nullable = false)
    private Instant createdAt;

    @Column(nullable = false)
    private Instant expiresAt;

    /** Non-null ⇒ token is al geroteerd (gerecycled naar een nieuwe rij). */
    @Column
    private Instant replacedAt;

    protected RefreshSession() {
    }

    public RefreshSession(String id, String userId, String householdId,
                          String tokenHash, Instant createdAt, Instant expiresAt) {
        this.id = id;
        this.userId = userId;
        this.householdId = householdId;
        this.tokenHash = tokenHash;
        this.createdAt = createdAt;
        this.expiresAt = expiresAt;
    }

    /** Rotatie: deze token is al ingewisseld — presentatie ervan = reuse. */
    public void markReplaced(Instant now) {
        this.replacedAt = now;
    }
}
