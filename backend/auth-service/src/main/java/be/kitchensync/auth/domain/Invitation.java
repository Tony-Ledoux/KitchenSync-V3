package be.kitchensync.auth.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import jakarta.persistence.UniqueConstraint;

import java.time.Instant;

/**
 * Uitnodiging van een huishoudenlid (API.md §3): opaque token, TTL 72h,
 * exact-eén-malige acceptatie (de "nooit dupliceren"-regel).
 * Het plaintext-token leeft alleen in de uitnodigings-e-mail + de link;
 * hier bewaren we het (het is geen sessie-secret zoals de refresh-token).
 */
@Entity
@Table(name = "invitations",
        uniqueConstraints = @UniqueConstraint(columnNames = "token"))
public class Invitation {

    @Id
    @Column(length = 36)
    private String id;

    @Column(name = "household_id", nullable = false, length = 36)
    private String householdId;

    /** Genormaliseerd (trim + lowercase) — de uitgenodigde identiteit. */
    @Column(nullable = false, length = 320)
    private String email;

    @Column(length = 280)
    private String note;

    @Column(nullable = false, unique = true, length = 64)
    private String token;

    /**
     * SHA-256 van de 6-cijferige code in dezelfde uitnodigings-e-mail (v0.1.17,
     * zelfde principe als {@link PasswordResetToken#codeHash}). De plaintext
     * leeft alleen in de e-mail. {@code null} op rijen vóór v0.1.17.
     */
    @Column(name = "code_hash", unique = true, length = 64)
    private String codeHash;

    @Column(name = "invited_by", nullable = false, length = 36)
    private String invitedBy;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 16)
    private InvitationStatus status;

    @Column(nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    @Column
    private Instant acceptedAt;

    @Column(name = "expires_at", nullable = false)
    private Instant expiresAt;

    protected Invitation() {
    }

    public Invitation(String id, String householdId, String email, String note,
                      String token, String codeHash, String invitedBy, Instant expiresAt) {
        this.id = id;
        this.householdId = householdId;
        this.email = email;
        this.note = note;
        this.token = token;
        this.codeHash = codeHash;
        this.invitedBy = invitedBy;
        this.status = InvitationStatus.PENDING;
        this.expiresAt = expiresAt;
    }

    public String getId() {
        return id;
    }

    public String getHouseholdId() {
        return householdId;
    }

    public String getEmail() {
        return email;
    }

    public String getNote() {
        return note;
    }

    public String getToken() {
        return token;
    }

    public String getCodeHash() {
        return codeHash;
    }

    public String getInvitedBy() {
        return invitedBy;
    }

    public InvitationStatus getStatus() {
        return status;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }

    public Instant getExpiresAt() {
        return expiresAt;
    }

    /** Acceptatie is definitief: PENDING → ACCEPTED, daarna nooit meer wijzigbaar. */
    public void markAccepted(Instant when) {
        this.status = InvitationStatus.ACCEPTED;
        this.acceptedAt = when;
    }

    public void markRevoked() {
        this.status = InvitationStatus.REVOKED;
    }
}
