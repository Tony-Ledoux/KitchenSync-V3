package be.kitchensync.planning.web.dto;

import java.time.LocalDate;
import java.util.List;

/**
 * Eén dag van het weekmenu-voorstel (API.md §5, v0.1.33):
 * {@code main} of {@code dessert} = {@code null} als er geen veilig
 * recept was (dan staat de reden in {@code warnings}).
 *
 * <p>{@code reason} (optioneel) wordt alleen gevuld door de
 * AI-generatie (API.md §8 {@code POST /ai/suggest-menu}); de
 * deterministische motor vult hem niet.
 */
public record WeekMenuDay(
        LocalDate date,
        List<String> birthday,
        boolean birthdayAbsent,
        RankedRecipe main,
        RankedRecipe dessert,
        List<String> warnings,
        String reason
) {
    public WeekMenuDay(LocalDate date, List<String> birthday, boolean birthdayAbsent,
                       RankedRecipe main, RankedRecipe dessert, List<String> warnings) {
        this(date, birthday, birthdayAbsent, main, dessert, warnings, null);
    }
}
