package be.kitchensync.ai.service;

import be.kitchensync.ai.menu.Candidate;
import be.kitchensync.ai.menu.InternalMenu;
import be.kitchensync.ai.menu.InternalMenuDay;

import java.util.List;

/**
 * De Nederlandse system- en user-prompts voor {@code POST /ai/suggest-menu}
 * (API.md §8, v0.1.33). Statelos: beide prompts zijn een pure functie van
 * het veilige weekmenu dat de planning-service leverde.
 *
 * <p>Belangrijk: de planning-service is <b>al</b> strikt-gefilterd op
 * allergenen + te-voorkomende producten van de aanwezigen — de LLM ziet dus
 * <i>alleen</i> veilige opties. De LLM mag uitsluitend <b>rangschikken</b>
 * (één main per dag kiezen, op een verjaardagsdag eventueel een dessert) en
 * een korte {@code reason} geven. Ze mag <b>geen</b> recept kiezen dat er
 * niet op staat (server-side validatie vangt dat, §8).
 */
final class MenuPromptBuilder {

    private MenuPromptBuilder() {
    }

    static String buildSystemPrompt() {
        return """
                Je bent een koks-assistent voor een Belgisch huishouden. Je \
                krijgt per dag van een week een lijst met REEDS VEILIGE recepten: \
                de server heeft ze al strikt gefilterd op allergenen en \
                te-voorkomende producten van wie die dag thuis is.

                Je taak: voor ELKE dag kiezen uit ALLEEN die gegeven lijst.
                1. "main": het recipeId van het beste hoofdgerecht uit die dag's \
                "main"-lijst (gebruik uitsluitend een recipeId dat er op staat).
                2. "dessert": ALLEEN op een verjaardagsdag — het recipeId van een \
                dessert uit die dag's "dessert"-lijst, of null als die dag geen \
                "dessert"-lijst heeft of je er géén kiest.
                3. "reason": maximaal 200 tekens, kort en Nederlands, waarom die \
                keuze past (bv. de voorkeur van de jarige, afwisseling, \
                seizoensgebondenheid). Geen medische claims.

                Weeg bij de keus mee: de score (hoger = meer gewaardeerd door de \
                aanwezigen), de aanwezige profielen en — op een verjaardagsdag — \
                dat de jarige er extra van moet smaken. Vermijd waar mogelijk \
                hetzelfde recept herhaald in de week.

                Antwoord met ENKEL een geldig JSON-object — geen markdown, geen \
                toelichting, geen codeblokken — exact met deze structuur:

                {
                  "days": [
                    {"date":"2026-01-01","main":"<recipeId uit main-lijst>",
                     "dessert":null,"reason":"korte toelichting"},
                    {"date":"2026-01-02","main":"<recipeId uit main-lijst>",
                     "dessert":"<recipeId uit dessert-lijst, alleen op een verjaardag>",
                     "reason":"korte toelichting"}
                  ]
                }
                """;
    }

    static String buildUserPrompt(InternalMenu menu) {
        StringBuilder b = new StringBuilder();
        b.append("Week van ").append(menu.from()).append('\n');
        if (menu.safeCount() > 0) {
            b.append("Veilige recepten voor het hele huishouden: ")
                    .append(menu.safeCount())
                    .append(menu.excludedCount() > 0
                            ? " (daarvan " + menu.excludedCount() + " uitgesloten wegens allergenen/voorkeuren)"
                            : "");
            b.append('\n');
        }

        for (InternalMenuDay day : menu.days()) {
            b.append('\n').append("== ").append(day.date()).append(" ==\n");
            if (!day.birthday().isEmpty()) {
                b.append("Verjaardag: profiel ").append(String.join(", ", day.birthday()));
                if (day.birthdayAbsent()) {
                    b.append(" (de jarige staat die dag AFWEZIG)");
                }
                b.append('\n');
            }
            if (!day.absent().isEmpty()) {
                b.append("Afwezig die dag: ").append(String.join(", ", day.absent())).append('\n');
            }
            b.append("Beschikbare hoofdgerechten (kies één als \"main\"):\n");
            appendCandidates(b, day.main());
            if (!day.dessert().isEmpty()) {
                b.append("Beschikbare desserts (kies één als \"dessert\", of null):\n");
                appendCandidates(b, day.dessert());
            } else {
                b.append("Dessert: (geen veilige dessert die dag — \"dessert\" = null)\n");
            }
        }
        b.append("\nKeus per dag — geef voor ELKE dag hierboven een entry in \"days\".\n");
        return b.toString();
    }

    private static void appendCandidates(StringBuilder b, List<Candidate> list) {
        if (list.isEmpty()) {
            b.append("  (geen veilig hoofdgerecht voor die dag)\n");
            return;
        }
        for (Candidate c : list) {
            b.append("  - ").append(c.recipeId()).append(": ").append(c.name());
            if (c.score() != null) {
                b.append(" (score ").append(c.score()).append(')');
            }
            if (c.warnings() != null && !c.warnings().isEmpty()) {
                b.append(" — ").append(String.join("; ", c.warnings()));
            }
            b.append('\n');
        }
    }
}
