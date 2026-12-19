package be.kitchensync.auth.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import lombok.Getter;
import lombok.Setter;

import java.time.Instant;

/**
 * Huishouden = de tenant (API.md §2.3). Leden en rollen wonen in {@link Membership}.
 */
@Entity
@Getter
@Setter
@Table(name = "households")
public class Household {

    @Id
    @Column(length = 36)
    private String id;

    @Column(nullable = false, length = 100)
    private String name;

    @Column(nullable = false, updatable = false)
    private Instant createdAt = Instant.now();

    protected Household() {
    }

    public Household(String id, String name) {
        this.id = id;
        this.name = name;
    }

}
