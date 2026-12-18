package be.kitchensync.planning.service;

import be.kitchensync.planning.client.AuthClient;
import be.kitchensync.planning.client.ProfileView;
import be.kitchensync.planning.client.RecipeClient;
import be.kitchensync.planning.client.RecipeInfo;
import be.kitchensync.planning.client.StockClient;
import be.kitchensync.planning.domain.Meal;
import be.kitchensync.planning.domain.MealType;
import be.kitchensync.planning.repository.MealRepository;
import be.kitchensync.planning.web.ApiException;
import be.kitchensync.planning.web.dto.MissingItemEntry;
import be.kitchensync.planning.web.dto.MissingItemsResponse;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.Set;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

/**
 * Unit-tests voor de missing-items-berekening (API.md §5, v0.1.34):
 * {@code (som verbruik weekmenu) − (voorraad) = tekort}, als positief
 * aantal op de lijst. Voorraad die door meerdere maaltijden gedeeld
 * wordt telt precies één keer mee (de kernregel). Zusterservices zijn
 * gemockt.
 */
@ExtendWith(MockitoExtension.class)
class MissingItemsServiceTest {

    private static final String USER = "u-1";
    private static final String HH = "h-1";
    private static final LocalDate FROM = LocalDate.of(2026, 6, 8);

    @Mock
    MealRepository meals;

    @Mock
    AuthClient auth;

    @Mock
    RecipeClient recipes;

    @Mock
    StockClient stock;

    MissingItemsService service;

    @BeforeEach
    void setUp() {
        service = new MissingItemsService(meals, auth, recipes, stock);
        // Standaard-context: één veilig profiel, productnaam bekend.
        lenient().when(auth.profiles(USER, HH))
                .thenReturn(List.of(profile(USER, Set.of())));
        lenient().when(recipes.productNames(USER, HH))
                .thenReturn(Map.of("prod-kip", "Kip"));
    }

    // ── De kernregel: (som verbruik) − (voorraad) ─────────────────────

    @Test
    void voorraadDektVolledigGeenTekort() {
        plan("r-1", "r-kip", "Kip 2 kg");
        when(recipes.candidates(USER, HH)).thenReturn(List.of(
                recipe("r-kip", ing("prod-kip", null, 2.0, "kg"))));
        when(stock.inventory(USER, HH)).thenReturn(stock("kg", 2.5)); // 2,5 kg in huis

        MissingItemsResponse res = service.compute(USER, HH, FROM, false);

        assertThat(res.unavailable()).isFalse();
        assertThat(res.mealsCount()).isEqualTo(1);
        assertThat(res.items()).isEmpty();
    }

    @Test
    void gedeeltelijkeVoorraadGeeftRestAlsPositiefTekort() {
        plan("r-1", "r-kip", "Kip 2 kg");
        when(recipes.candidates(USER, HH)).thenReturn(List.of(
                recipe("r-kip", ing("prod-kip", null, 2.0, "kg"))));
        when(stock.inventory(USER, HH)).thenReturn(stock("kg", 1.0)); // 1 kg in huis

        MissingItemsResponse res = service.compute(USER, HH, FROM, false);

        assertThat(res.items()).containsExactly(
                new MissingItemEntry("Kip", 1.0, "kg", List.of()));
    }

    @Test
    void gedeeldeVoorraadTeltEenKeerMeeNietPerMaaltijd() {
        // Twee maaltijden × 2,0 kg = 4,0 kg vereist; 3,0 kg voorraad
        // (gedeeld!) → tekort 1,0 kg — NIET 0 (per maaltijd 2−3 < 0)
        // en NIET 2,0 (per maaltijd 2−1).
        plan("r-1", "r-kip", "Kip 2 kg");
        plan("r-2", "r-kip", "Kip 2 kg");
        when(recipes.candidates(USER, HH)).thenReturn(List.of(
                recipe("r-kip", ing("prod-kip", null, 2.0, "kg"))));
        when(stock.inventory(USER, HH)).thenReturn(stock("kg", 3.0));

        MissingItemsResponse res = service.compute(USER, HH, FROM, false);

        assertThat(res.items()).containsExactly(
                new MissingItemEntry("Kip", 1.0, "kg", List.of()));
    }

    @Test
    void eenheidDieNietMatchtTeltNietMee() {
        // Recept in kg, voorraad in gram → géén match (geen omrekening)
        // → de volledige recept-hoeveelheid is het tekort.
        plan("r-1", "r-kip", "Kip 2 kg");
        when(recipes.candidates(USER, HH)).thenReturn(List.of(
                recipe("r-kip", ing("prod-kip", null, 2.0, "kg"))));
        when(stock.inventory(USER, HH)).thenReturn(stock("gram", 5000.0));

        MissingItemsResponse res = service.compute(USER, HH, FROM, false);

        assertThat(res.items()).containsExactly(
                new MissingItemEntry("Kip", 2.0, "kg", List.of()));
    }

    @Test
    void customNameIngredientWordtMeegenomenMetRuweHoeveelheid() {
        // Niet te matchen met de voorraad → zelfdeveilig-filosofie:
        // de ruwe recept-hoeveelheid staat op de lijst.
        plan("r-1", "r-veggie", "Veggie");
        when(recipes.candidates(USER, HH)).thenReturn(List.of(
                recipe("r-veggie", ing(null, "verse kruiden", 1.0, "bos"))));
        when(stock.inventory(USER, HH)).thenReturn(stock(List.of()));

        MissingItemsResponse res = service.compute(USER, HH, FROM, false);

        assertThat(res.items()).containsExactly(
                new MissingItemEntry("verse kruiden", 1.0, "bos", List.of()));
    }

    @Test
    void vermijdeProductKrijgtAvoidedByVanElkProfiel() {
        when(auth.profiles(USER, HH)).thenReturn(List.of(
                profile("u-1", Set.of("prod-x")),
                profile("c-1", Set.of("prod-x"))));
        plan("r-1", "r-1", "Recept");
        when(recipes.candidates(USER, HH)).thenReturn(List.of(
                recipe("r-1", ing("prod-x", null, 0.5, "kg"))));
        when(recipes.productNames(USER, HH)).thenReturn(Map.of("prod-x", "X-voeding"));
        when(stock.inventory(USER, HH)).thenReturn(stock(List.of()));

        MissingItemsResponse res = service.compute(USER, HH, FROM, false);

        assertThat(res.items()).hasSize(1);
        MissingItemEntry e = res.items().get(0);
        assertThat(e.name()).isEqualTo("X-voeding");
        assertThat(e.quantity()).isEqualTo(0.5);
        assertThat(e.unit()).isEqualTo("kg");
        assertThat(e.avoidedBy()).containsExactlyInAnyOrder("u-1", "c-1");
    }

    @Test
    void zonderGeplandeMaaltijdenIsDeLijstLeegZonderRecipeOfStockCalls() {
        // Auth-profielen Wél opvragen (lidmaatschap = tenancy-validatie),
        // maar zonder maaltijden stoppen we daar: geen recipe- of stock-calls.
        when(meals.findByHouseholdIdAndDateBetween(
                eq(HH), eq(FROM), eq(FROM.plusDays(6)))).thenReturn(List.of());

        MissingItemsResponse res = service.compute(USER, HH, FROM, false);

        assertThat(res.items()).isEmpty();
        assertThat(res.mealsCount()).isZero();
        verifyNoInteractions(recipes, stock);
    }

    // ── Context-onbereikbaar: strict (502) vs. preview (hint) ─────────

    @Test
    void voorraadOnbereikbaarStrictGeeft502() {
        plan("r-1", "r-kip", "Kip 2 kg");
        when(recipes.candidates(USER, HH)).thenReturn(List.of(
                recipe("r-kip", ing("prod-kip", null, 2.0, "kg"))));
        when(stock.inventory(USER, HH)).thenReturn(new StockClient.StockResult(List.of(), false));

        assertThatThrownBy(() -> service.compute(USER, HH, FROM, true))
                .isInstanceOf(ApiException.class)
                .hasFieldOrPropertyWithValue("status", 502)
                .hasFieldOrPropertyWithValue("code", "CONTEXT_UNAVAILABLE");
    }

    @Test
    void voorraadOnbereikbaarPreviewToontUnavailableHint() {
        plan("r-1", "r-kip", "Kip 2 kg");
        when(recipes.candidates(USER, HH)).thenReturn(List.of(
                recipe("r-kip", ing("prod-kip", null, 2.0, "kg"))));
        when(stock.inventory(USER, HH)).thenReturn(new StockClient.StockResult(List.of(), false));

        MissingItemsResponse res = service.compute(USER, HH, FROM, false);

        assertThat(res.unavailable()).isTrue();
        assertThat(res.items()).isEmpty();
    }

    @Test
    void auth404PropageertOokBijPreviewNietZachten() {
        // Anti-lek heeft prioriteit: buiten-je-tenant is 404,
        // nooit een 502-equivalent of een "unavailable"-hint.
        // (Er óók een geplande maaltijd moet zijn, anders keert de
        // service vroegtijdig terug en roept auth niet aan.)
        plan("r-1", "r-kip", "Kip");
        when(auth.profiles(USER, HH)).thenThrow(
                new ApiException(404, "RESOURCE_NOT_FOUND", "Geen toegang."));

        assertThatThrownBy(() -> service.compute(USER, HH, FROM, false))
                .isInstanceOf(ApiException.class)
                .hasFieldOrPropertyWithValue("status", 404);
    }

    // ── direct: availableFor (unit-match, case-insensitief) ───────────

    @Test
    void availableForMatchtProductIdEnUnitCaseInsensitive() {
        List<StockClient.StockItem> stock = List.of(
                new StockClient.StockItem("p-1", "KG", 1.0),
                new StockClient.StockItem("p-1", "gram", 250.0), // andere unit → telt níét mee
                new StockClient.StockItem("p-2", "kg", 9.0));    // ander product → níét mee

        assertThat(MissingItemsService.availableFor(stock, "p-1", "kg")).isEqualTo(1.0);
    }

    // ── helpers ───────────────────────────────────────────────────────

    /** Plandeert een maaltijd; de stub leedt steeds de VOLLEDIGE lijst. */
    private final java.util.ArrayList<Meal> planned = new java.util.ArrayList<>();

    private void plan(String id, String recipeId, String name) {
        planned.add(new Meal(id, HH, FROM, recipeId, name, MealType.MAIN));
        lenient().when(meals.findByHouseholdIdAndDateBetween(
                eq(HH), eq(FROM), eq(FROM.plusDays(6))))
                .thenAnswer(inv -> List.copyOf(planned));
    }

    private static RecipeInfo recipe(String id, RecipeInfo.Ingredient... ings) {
        return new RecipeInfo(id, "Naam", "hoofdgerechten", List.of(ings));
    }

    private static RecipeInfo.Ingredient ing(String productId, String customName,
                                             double quantity, String unit) {
        return new RecipeInfo.Ingredient(productId, customName, quantity, unit);
    }

    private static ProfileView profile(String id, Set<String> avoid) {
        return new ProfileView(id, "N", null, Set.of(), avoid);
    }

    private static StockClient.StockResult stock(List<StockClient.StockItem> items) {
        return new StockClient.StockResult(items, true);
    }

    private static StockClient.StockResult stock(String unit, double qty) {
        return stock(List.of(new StockClient.StockItem("prod-kip", unit, qty)));
    }
}
