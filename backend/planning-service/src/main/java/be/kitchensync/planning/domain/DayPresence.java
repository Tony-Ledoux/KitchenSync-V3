package be.kitchensync.planning.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.IdClass;
import jakarta.persistence.Table;
import jakarta.persistence.UniqueConstraint;

import java.time.LocalDate;
import java.util.List;

/**
 * Aanwezigheid per dag (API.md §5, v0.1.33).
 *
 * <p>Onthoudt <b>alleen de afwezige</b> profielen: géén rij voor een dag
 * = iedereen aanwezig (default). Alleen-afwezig opslaan houdt de default
 * gratis (nul rijen) en is nieuw-lidveilig: een nieuw profiel is
 * automatisch aanwezig zonder migratie.
 *
 * <p>De lijst woont als JSON-string in één kolom (kleine lijst van
 * profiel-ids — user-ids of kindprofiel-ids; planning-service lost ze
 * bewust níét op, loslopende microservices). De ids zijn UUID's, dus de
 * JSON-codering is triviaal en deterministisch (géén JSON-library nodig
 * in de entity).
 */
@Entity
@Table(name = "day_presence", uniqueConstraints = {
        @UniqueConstraint(name = "uk_presence_household_date",
                columnNames = {"household_id", "date"})
})
@IdClass(DayPresence.DayPresenceKey.class)
public class DayPresence {

    @Id
    @Column(name = "household_id", nullable = false, length = 36)
    private String householdId;

    @Id
    @Column(name = "date", nullable = false)
    private LocalDate date;

    /** JSON-array van afwezige profiel-ids; leeg = {@code []}. */
    @Column(name = "absent_profile_ids")
    private String absentProfileIdsJson = "[]";

    public record DayPresenceKey(String householdId, LocalDate date) {
    }

    protected DayPresence() {
    }

    public DayPresence(String householdId, LocalDate date, List<String> absentProfileIds) {
        this.householdId = householdId;
        this.date = date;
        setAbsentProfileIds(absentProfileIds);
    }

    public String getHouseholdId() {
        return householdId;
    }

    public LocalDate getDate() {
        return date;
    }

    /** Afwezige profiel-ids (altijd een lijst, ook leeg). */
    public List<String> getAbsentProfileIds() {
        if (absentProfileIdsJson == null || absentProfileIdsJson.isBlank()) {
            return List.of();
        }
        String body = absentProfileIdsJson.trim();
        if (body.equals("[]")) {
            return List.of();
        }
        if (!body.startsWith("[") || !body.endsWith("]")) {
            // Onleesbare kolom (handbewerkte dev-DB): behandel als "niemand afwezig"
            // in plaats van een 500 over één dag — de app mag het weer repareren.
            return List.of();
        }
        body = body.substring(1, body.length() - 1).trim();
        if (body.isEmpty()) {
            return List.of();
        }
        List<String> out = new java.util.ArrayList<>();
        for (String part : body.split(",")) {
            String p = part.trim();
            if (p.length() >= 2 && p.startsWith("\"") && p.endsWith("\"")) {
                p = p.substring(1, p.length() - 1);
            }
            if (!p.isBlank()) {
                out.add(p);
            }
        }
        return List.copyOf(out);
    }

    /** Volledige vervanging van de afwezig-lijst (API.md §5). */
    public void setAbsentProfileIds(List<String> ids) {
        List<String> clean = (ids == null ? List.<String>of() : ids).stream()
                .filter(i -> i != null && !i.isBlank())
                .distinct()
                .toList();
        StringBuilder sb = new StringBuilder("[");
        for (int i = 0; i < clean.size(); i++) {
            if (i > 0) {
                sb.append(',');
            }
            sb.append('"').append(clean.get(i).replace("\\", "\\\\").replace("\"", "\\\"")).append('"');
        }
        this.absentProfileIdsJson = sb.append(']').toString();
    }

    public String getAbsentProfileIdsJson() {
        return absentProfileIdsJson;
    }

    public void setAbsentProfileIdsJson(String absentProfileIdsJson) {
        this.absentProfileIdsJson = absentProfileIdsJson;
    }
}
