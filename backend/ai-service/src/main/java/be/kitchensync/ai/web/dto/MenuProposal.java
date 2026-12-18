package be.kitchensync.ai.web.dto;

import java.time.LocalDate;
import java.util.List;

/**
 * AI-weekmenu-voorstel (API.md §8, v0.1.33) — het retour van
 * {@code POST /ai/suggest-menu}.
 *
 * <p>Zelfde vorm als {@code POST /planning/week-menu} (API.md §5,
 * {@code WeekMenuProposal}), met daarin per dag een optionele {@code reason}
 * (max 200 tekens) die de LLM gaf. De app toont het voorstel en pas na
 * expliciete goedkeuring {@code apply}-t ze het via
 * {@code POST /planning/week-menu/apply} (API.md §5).
 *
 * <p>Veiligheid: de service kiest per dag <b>alleen</b> uit de veilige
 * (strikt-gefilterde) kandidatenlijsten die de planning-service levert —
 * een hallucineerde/andere {@code recipeId} valt terug op de best
 * beoordeelde optie van die dag (server-side validatie, §8).
 */
public record MenuProposal(
        LocalDate from,
        long safeCount,
        long excludedCount,
        List<Day> days
) {

    /**
     * Eén dag van het voorstel: {@code main} of {@code dessert} =
     * {@code null} als er geen veilig recept was (reden in
     * {@code warnings}). {@code reason} = de LLM-toelichting (optioneel).
     */
    public record Day(
            LocalDate date,
            List<String> birthday,
            boolean birthdayAbsent,
            RankedRecipe main,
            RankedRecipe dessert,
            List<String> warnings,
            String reason
    ) {
    }

    /** Eén gekozen recept (zelfde vorm als §5 {@code RankedRecipe}). */
    public record RankedRecipe(
            String recipeId,
            String name,
            Double score,
            List<String> warnings
    ) {
    }
}
