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
 * M:N lidmaatschap user ↔ huishouden (API.md §2.3).
 * De tenant-context van een sessie = één rij hier.
 */
@Entity
@Table(name = "memberships",
        uniqueConstraints = @UniqueConstraint(columnNames = {"household_id", "user_id"}))
public class Membership {

    @Id
    @Column(length = 36)
    private String id;

    @Column(name = "household_id", nullable = false, length = 36)
    private String householdId;

    @Column(name = "user_id", nullable = false, length = 36)
    private String userId;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 16)
    private HouseholdRole role;

    @Column(nullable = false, updatable = false)
    private Instant addedAt = Instant.now();

    protected Membership() {
    }

    public Membership(String householdId, String userId, HouseholdRole role) {
        this(java.util.UUID.randomUUID().toString(), householdId, userId, role);
    }

    public Membership(String id, String householdId, String userId, HouseholdRole role) {
        this.id = id;
        this.householdId = householdId;
        this.userId = userId;
        this.role = role;
    }

    public String getId() {
        return id;
    }

    public String getHouseholdId() {
        return householdId;
    }

    public String getUserId() {
        return userId;
    }

    public HouseholdRole getRole() {
        return role;
    }

    public void setRole(HouseholdRole role) {
        this.role = role;
    }

    public Instant getAddedAt() {
        return addedAt;
    }
}
