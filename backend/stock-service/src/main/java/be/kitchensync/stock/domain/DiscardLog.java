package be.kitchensync.stock.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.Index;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import lombok.Getter;

import java.time.Instant;
import java.util.UUID;

/**
 * Logregel per verwijderd voorraaditem (API.md §6, v0.1.35).
 *
 * <p>Geschreven door {@code DELETE /stock/inventory/{id}} — de bron van de
 * Home-dashboard-stats "weggegooid & verlopen" (vorige week / maand / jaar).
 * Onwijzigbaar (alleen-lezen na het schrijven); het huishoudens-cascade
 * (API.md §3) wist de regels van een verwijderd huishouden.
 *
 * <p>{@code itemName} is de naam op het moment van verwijdering (vrij item:
 * {@code customName}; catalogusproduct: {@code null} — die naam woont bij
 * recipe-service) en is alleen informatief: de stats tellen items, niet
 * namen.
 */
@Entity
@Table(name = "discard_logs", indexes = {
        @Index(name = "idx_discard_household_time", columnList = "household_id, discarded_at")
})
@Getter
public class DiscardLog {

    @Id
    @Column(length = 36)
    private String id;

    @Column(name = "household_id", nullable = false, length = 36)
    private String householdId;

    /** Naam op het moment van verwijderen; {@code null} = catalogusproduct. */
    @Column(name = "item_name", length = 200)
    private String itemName;

    /** Hoeveelheid op het moment van verwijderen (informatief). */
    @Column(nullable = false)
    private double quantity;

    /** Eenheid op het moment van verwijderen (informatief). */
    @Column(nullable = false, length = 50)
    private String unit;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false, length = 20)
    private DiscardReason reason;

    /** Tijdstip van verwijderen — de basis van de week/maand/jaar-vensters. */
    @Column(name = "discarded_at", nullable = false, updatable = false)
    private Instant discardedAt = Instant.now();

    protected DiscardLog() {
    }

    public DiscardLog(String householdId,
                      String itemName,
                      double quantity,
                      String unit,
                      DiscardReason reason) {
        this(householdId, itemName, quantity, unit, reason, Instant.now());
    }

    /**
     * Met expliciet tijdstip — alleen voor tests (venster-bucketing); de
     * product-flow gebruikt {@code Instant.now()}.
     */
    public DiscardLog(String householdId,
                      String itemName,
                      double quantity,
                      String unit,
                      DiscardReason reason,
                      Instant discardedAt) {
        this.id = UUID.randomUUID().toString();
        this.householdId = householdId;
        this.itemName = (itemName == null || itemName.isBlank()) ? null : itemName;
        this.quantity = quantity;
        this.unit = unit;
        this.reason = reason;
        this.discardedAt = discardedAt;
    }
}
