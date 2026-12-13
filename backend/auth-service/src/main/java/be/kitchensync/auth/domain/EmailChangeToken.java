package be.kitchensync.auth.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import jakarta.persistence.UniqueConstraint;

import java.time.Instant;

/**
 * Eénmalige e-mailadres-wijziging via verificatie (API.md §3, v0.1.13).
 *
 * <p>Zelfde principe als {@link PasswordResetToken}: drie secrets per
 * record, in de DB allemaal als **SHA-256-hash** — de link-{@code token}
 * (deep link), de 6-cijferige {@code code} (mens-invoerbaar, lage
 * entropie) en de gemitte {@code confirmToken} (de high-entropy token die
 * de app krijgt na een geslaagde code-check). De plaintext leeft alleen in
 * de e-mail en tijdelijk in het geheugen: een gelekte DB lekt geen
 * bruikbare wijzigingsmachtigingen.
 *
 * <p>Tenancy/identiteit: de wijziging hoort bij één user
 * ({@code userId}), en beide adressen worden meegenomen
 * ({@code oldEmail}/{@code newEmail}, genormaliseerd) zodat de
 * code-check op het <b>nieuwe</b> adres kan binden (zelfde binding-patroon
 * als password-reset v0.1.8).
 *
 * <p>Levenscyclus: actief tot {@code usedAt} (éénmalig) of {@code expiresAt}
 * (TTL 1 uur). Een nieuw request van dezelfde user vervangt het oude record
 * — er is dus maximaal één actief record per user. De code en de gemitte
 * token sluiten op dezelfde {@code usedAt}/{@code expiresAt}: één record,
 * éénmalig.
 */
@Entity
@Table(name = "email_change_requests",
        uniqueConstraints = @UniqueConstraint(columnNames = "token_hash"))
public class EmailChangeToken {

    @Id
    @Column(length = 36)
    private String id;

    @Column(name = "user_id", nullable = false, length = 36)
    private String userId;

    /** E-mailadres van de user op het moment van het verzoek (genormaliseerd). */
    @Column(name = "old_email", nullable = false, length = 255)
    private String oldEmail;

    /** Het nieuwe adres dat verifieerd moet worden (genormaliseerd). */
    @Column(name = "new_email", nullable = false, length = 255)
    private String newEmail;

    @Column(name = "token_hash", nullable = false, unique = true, length = 64)
    private String tokenHash;

    /** SHA-256 van de 6-cijferige code uit dezelfde verificatie-e-mail. */
    @Column(name = "code_hash", unique = true, length = 64)
    private String codeHash;

    /**
     * SHA-256 van de gemitte high-entropy token: de app ontvangt de
     * plaintext na een geslaagde code-check en gebruikt die voor confirm.
     * {@code null} zolang geen code-check geslaagd is (deep-link-flow).
     */
    @Column(name = "confirm_token_hash", unique = true, length = 64)
    private String confirmTokenHash;

    @Column(nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    @Column(name = "expires_at", nullable = false)
    private Instant expiresAt;

    /** Non-null ⇒ de wijziging is al bevestigd (éénmalig). */
    @Column
    private Instant usedAt;

    protected EmailChangeToken() {
    }

    public EmailChangeToken(String id, String userId, String oldEmail, String newEmail,
                            String tokenHash, String codeHash, Instant expiresAt) {
        this.id = id;
        this.userId = userId;
        this.oldEmail = oldEmail;
        this.newEmail = newEmail;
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

    public String getOldEmail() {
        return oldEmail;
    }

    public String getNewEmail() {
        return newEmail;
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
