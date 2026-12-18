package be.kitchensync.ai.service;

import be.kitchensync.ai.menu.Candidate;
import be.kitchensync.ai.menu.InternalMenu;
import be.kitchensync.ai.menu.InternalMenuDay;
import be.kitchensync.ai.web.ApiException;
import be.kitchensync.ai.web.dto.MenuProposal;
import be.kitchensync.ai.web.dto.MenuProposal.Day;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/**
 * Unit-tests voor {@link MenuProposalParser} (API.md §8, v0.1.33):
 * server-side validatie van het LLM-antwoord tegen de veilige
 * kandidatenlijsten van de planning-service:
 * <ul>
 *   <li>hallucineerde recipeId → fallback op de best beoordeelde optie;</li>
 *   <li>vergeten dag → fallback op de best beoordeelde optie;</li>
 *   <li>dessert alleen op een verjaardagsdag, anders {@code null};</li>
 *   <li>{@code reason} max 200 tekens;</li>
 *   <li>geen veilig recept → {@code main: null} + warning;</li>
 *   <li>onherkenbaar antwoord → {@code 502 LLM_RESPONSE_INVALID}.</li>
 * </ul>
 */
class MenuProposalParserTest {

    private static final LocalDate D0 = LocalDate.parse("2026-06-08");
    private static final LocalDate D1 = LocalDate.parse("2026-06-09");

    private static Candidate c(String id, String name, double score) {
        return new Candidate(id, name, score, List.of());
    }

    private static InternalMenu menu(InternalMenuDay... days) {
        return new InternalMenu(D0, 4, 2, List.of(days));
    }

    private static InternalMenuDay day(LocalDate date, boolean birthday,
                                       List<Candidate> mains, List<Candidate> desserts) {
        return new InternalMenuDay(date, birthday ? List.of("u-1") : List.of(),
                false, List.of("u-1", "u-2"), List.of(),
                mains, desserts);
    }

    @Test
    void picksLlmChoiceWhenInSafeList() {
        InternalMenu m = menu(
                day(D0, false, List.of(c("r-kip", "Kip", 5.0), c("r-veggie", "Veggie", 3.0)), List.of()));
        String llm = """
                {"days":[{"date":"2026-06-08","main":"r-veggie","dessert":null,"reason":"Veggie dag."}]}
                """;

        MenuProposal p = MenuProposalParser.parse(llm, m);

        Day d0 = p.days().get(0);
        assertThat(d0.main().recipeId()).isEqualTo("r-veggie");
        assertThat(d0.main().score()).isEqualTo(3.0);
        assertThat(d0.dessert()).isNull();
        assertThat(d0.reason()).isEqualTo("Veggie dag.");
        // Hoofdkenmerken van het veilige basis-antwoord worden doorgegeven:
        assertThat(p.from()).isEqualTo(D0);
        assertThat(p.safeCount()).isEqualTo(4);
        assertThat(p.excludedCount()).isEqualTo(2);
    }

    @Test
    void hallucinatedRecipeFallsBackToBestRated() {
        InternalMenu m = menu(
                day(D0, false, List.of(c("r-kip", "Kip", 5.0), c("r-veggie", "Veggie", 3.0)), List.of()));
        String llm = """
                {"days":[{"date":"2026-06-08","main":"r-pinda","dessert":null,"reason":"?"}]}
                """;

        MenuProposal p = MenuProposalParser.parse(llm, m);

        // r-pinda staat niet in de veilige lijst → de best beoordeelde optie (r-kip).
        assertThat(p.days().get(0).main().recipeId()).isEqualTo("r-kip");
    }

    @Test
    void missingDayFallsBackAndKeepsAllDays() {
        InternalMenu m = menu(
                day(D0, false, List.of(c("r-kip", "Kip", 5.0)), List.of()),
                day(D1, false, List.of(c("r-soep", "Soep", 4.0)), List.of()));
        // De LLM vergeten dag 1:
        String llm = """
                {"days":[{"date":"2026-06-08","main":"r-kip","dessert":null,"reason":"ok"}]}
                """;

        MenuProposal p = MenuProposalParser.parse(llm, m);

        assertThat(p.days()).hasSize(2);
        Day d1 = p.days().get(1);
        assertThat(d1.main().recipeId()).isEqualTo("r-soep");
        assertThat(d1.reason()).isNull(); // vergeten dag → géén LLM-reason
    }

    @Test
    void dessertOnlyOnBirthdayDay() {
        InternalMenu m = menu(
                day(D0, false, List.of(c("r-kip", "Kip", 5.0)), List.of(c("r-taart", "Taart", 4.0))),
                day(D1, true, List.of(c("r-kip", "Kip", 5.0)), List.of(c("r-taart", "Taart", 4.0))));
        // De LLM stelt op dag 0 (géén verjaardag) een dessert voor:
        String llm = """
                {"days":[{"date":"2026-06-08","main":"r-kip","dessert":"r-taart","reason":"?"},
                         {"date":"2026-06-09","main":"r-kip","dessert":"r-taart","reason":"Verjaardag."}]}
                """;

        MenuProposal p = MenuProposalParser.parse(llm, m);

        assertThat(p.days().get(0).dessert()).isNull();       // géén verjaardag → null
        assertThat(p.days().get(1).dessert().recipeId()).isEqualTo("r-taart"); // verjaardag → ok
    }

    @Test
    void reasonIsTruncatedToTwoHundredCharacters() {
        String longReason = "a".repeat(300);
        InternalMenu m = menu(
                day(D0, false, List.of(c("r-kip", "Kip", 5.0)), List.of()));
        String llm = """
                {"days":[{"date":"2026-06-08","main":"r-kip","dessert":null,"reason":"%s"}]}
                """.formatted(longReason.replace("\"", "\\\""));

        MenuProposal p = MenuProposalParser.parse(llm, m);

        assertThat(p.days().get(0).reason()).hasSize(200);
    }

    @Test
    void dayWithoutSafeRecipeHasNullMainAndWarning() {
        InternalMenu m = menu(
                day(D0, false, List.of(), List.of()));
        String llm = """
                {"days":[{"date":"2026-06-08","main":null,"dessert":null,"reason":"geen"}]}
                """;

        MenuProposal p = MenuProposalParser.parse(llm, m);

        Day d0 = p.days().get(0);
        assertThat(d0.main()).isNull();
        assertThat(d0.warnings()).hasSize(1);
        assertThat(d0.warnings().get(0)).contains("Geen veilig hoofdgerecht");
    }

    @Test
    void markdownFencedAnswerStillParses() {
        InternalMenu m = menu(
                day(D0, false, List.of(c("r-kip", "Kip", 5.0)), List.of()));
        String llm = """
                ```json
                {"days":[{"date":"2026-06-08","main":"r-kip","dessert":null,"reason":"ok"}]}
                ```
                """;

        MenuProposal p = MenuProposalParser.parse(llm, m);

        assertThat(p.days().get(0).main().recipeId()).isEqualTo("r-kip");
    }

    @Test
    void emptyAnswerIsInvalid() {
        InternalMenu m = menu(
                day(D0, false, List.of(c("r-kip", "Kip", 5.0)), List.of()));

        assertThatThrownBy(() -> MenuProposalParser.parse("", m))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> {
                    ApiException api = (ApiException) ex;
                    assertThat(api.getStatus()).isEqualTo(502);
                    assertThat(api.getCode()).isEqualTo("LLM_RESPONSE_INVALID");
                });
    }

    @Test
    void malformedJsonIsInvalid() {
        InternalMenu m = menu(
                day(D0, false, List.of(c("r-kip", "Kip", 5.0)), List.of()));

        assertThatThrownBy(() -> MenuProposalParser.parse("Dit is geen JSON, sorry.", m))
                .isInstanceOf(ApiException.class)
                .satisfies(ex -> {
                    ApiException api = (ApiException) ex;
                    assertThat(api.getStatus()).isEqualTo(502);
                    assertThat(api.getCode()).isEqualTo("LLM_RESPONSE_INVALID");
                });
    }
}
