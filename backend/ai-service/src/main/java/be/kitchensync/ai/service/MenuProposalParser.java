package be.kitchensync.ai.service;

import be.kitchensync.ai.menu.Candidate;
import be.kitchensync.ai.menu.InternalMenu;
import be.kitchensync.ai.menu.InternalMenuDay;
import be.kitchensync.ai.web.ApiException;
import be.kitchensync.ai.web.dto.MenuProposal;
import be.kitchensync.ai.web.dto.MenuProposal.Day;
import be.kitchensync.ai.web.dto.MenuProposal.RankedRecipe;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Parse + validatie van het ruwe LLM-antwoord van {@code POST /ai/suggest-menu}
 * (API.md §8, v0.1.33) naar een {@link MenuProposal}, gecontroleerd tegen de
 * veilige kandidatenlijsten van de planning-service.
 *
 * <p>Veiligheidsregels (server-side, API.md §8):
 * <ul>
 *   <li>de LLM kiest per dag <b>alleen</b> uit die dag's veilige
 *       {@code main} (en op een verjaardagsdag {@code dessert})-lijst;</li>
 *   <li>een recipeId dat <b>niet</b> in die lijst staat (hallucinatie) óf een
 *       dag die de LLM is vergeten → <b>fallback</b> op de best beoordeelde
 *       optie van die dag (de planning-service rangschikt hoogste eerst, dus
 *       {@code list.get(0)});</li>
 *   <li>dessert alleen op een verjaardagsdag; anders {@code null};</li>
 *   <li>geen veilig recept op een dag → {@code main: null} + warning
 *       (zelfde gedrag als de deterministische motor, §5).</li>
 * </ul>
 *
 * <p>Package-private omdat de unit-tests het rechtstreeks drijven met een
 * valse planning-service (geen echte provider nodig).
 */
final class MenuProposalParser {

    private static final int MAX_REASON = 200;

    /** Gedeelde mapper voor het parsen van het LLM-antwoord. */
    private static final ObjectMapper JSON = new ObjectMapper();

    /** Wat de LLM per dag mag teruggeven: main/dessert = recipeId, reason. */
    private record LlmDay(String main, String dessert, String reason) {
    }

    private MenuProposalParser() {
    }

    /** Het ruwe LLM-antwoord → een gevalideerd {@link MenuProposal}. */
    static MenuProposal parse(String raw, InternalMenu menu) {
        if (raw == null || raw.isBlank()) {
            throw invalid("De AI gaf een leeg antwoord — probeer het nog een keer.");
        }
        JsonNode root;
        try {
            root = jsonReadTree(raw);
        } catch (RuntimeException e) {
            throw invalid("De AI gaf een onherkenbaar weekmenu — probeer het nog een keer.");
        }
        if (root == null || !root.isObject()) {
            throw invalid("De AI gaf een onherkenbaar weekmenu — probeer het nog een keer.");
        }

        // LLM-antwoord per dag in een map (date → keuze).
        Map<LocalDate, LlmDay> byDate = new LinkedHashMap<>();
        for (JsonNode d : root.path("days")) {
            if (!d.isObject()) {
                continue;
            }
            LocalDate date = parseDate(d.path("date"));
            if (date == null) {
                continue;
            }
            byDate.put(date, new LlmDay(
                    text(d.path("main")),
                    text(d.path("dessert")),
                    reason(d.path("reason"))));
        }

        List<Day> days = new ArrayList<>();
        for (InternalMenuDay day : menu.days()) {
            LlmDay llm = byDate.get(day.date());
            List<Candidate> mains = day.main() == null ? List.of() : day.main();
            List<Candidate> desserts = day.dessert() == null ? List.of() : day.dessert();
            boolean birthday = !day.birthday().isEmpty();

            RankedRecipe main = pick(llm == null ? null : llm.main(), mains);
            RankedRecipe dessert = birthday ? pick(llm == null ? null : llm.dessert(), desserts) : null;

            List<String> warnings = new ArrayList<>();
            if (main == null) {
                warnings.add("Geen veilig hoofdgerecht voor die dag — de strikte filter "
                        + "(allergenen + te-voorkomende producten van de aanwezigen) "
                        + "laat geen recept over. Gebruik 'recept genereren' of pas het "
                        + "aanwezigheids-/profieloverzicht aan.");
            } else if (main.warnings() != null) {
                warnings.addAll(main.warnings());
            }

            days.add(new Day(day.date(), day.birthday(), day.birthdayAbsent(),
                    main, dessert, List.copyOf(warnings),
                    llm == null ? null : llm.reason()));
        }

        return new MenuProposal(menu.from(), menu.safeCount(), menu.excludedCount(),
                List.copyOf(days));
    }

    /**
     * Kies het recept dat de LLM gaf <b>als</b> het in de veilige lijst staat,
     * anders de best beoordeelde ({@code list.get(0)} — de planning-service
     * rangschikt hoogste eerst). Lege lijst → {@code null}.
     */
    private static RankedRecipe pick(String llmRecipeId, List<Candidate> list) {
        if (list.isEmpty()) {
            return null;
        }
        if (llmRecipeId != null) {
            for (Candidate c : list) {
                if (llmRecipeId.equals(c.recipeId())) {
                    return toDto(c);
                }
            }
        }
        return toDto(list.get(0));
    }

    private static RankedRecipe toDto(Candidate c) {
        return new RankedRecipe(
                c.recipeId(), c.name(), c.score(),
                c.warnings() == null ? List.of() : List.copyOf(c.warnings()));
    }

    // ── JSON-helpers ────────────────────────────────────────────────────

    private static JsonNode jsonReadTree(String raw) {
        String text = raw.trim();
        if (text.startsWith("```")) {
            int firstNewline = text.indexOf('\n');
            if (firstNewline > 0) {
                text = text.substring(firstNewline + 1);
            }
            if (text.endsWith("```")) {
                text = text.substring(0, text.length() - 3);
            }
            text = text.trim();
        }
        int start = text.indexOf('{');
        int end = text.lastIndexOf('}');
        if (start < 0 || end <= start) {
            throw new IllegalArgumentException("no JSON object");
        }
        String candidate = text.substring(start, end + 1);
        try {
            return JSON.readTree(candidate);
        } catch (RuntimeException e) {
            throw new IllegalArgumentException("invalid JSON: " + e.getMessage(), e);
        }
    }

    private static String reason(JsonNode v) {
        if (v == null || !v.isString()) {
            return null;
        }
        String r = v.asString().trim();
        if (r.isEmpty()) {
            return null;
        }
        return r.length() > MAX_REASON ? r.substring(0, MAX_REASON) : r;
    }

    private static String text(JsonNode v) {
        return v != null && v.isString() ? v.asString() : null;
    }

    private static LocalDate parseDate(JsonNode v) {
        if (v == null || !v.isString() || v.asString().isBlank()) {
            return null;
        }
        try {
            return LocalDate.parse(v.asString().trim());
        } catch (RuntimeException e) {
            return null;
        }
    }

    private static ApiException invalid(String message) {
        return new ApiException(502, "LLM_RESPONSE_INVALID", message);
    }
}
