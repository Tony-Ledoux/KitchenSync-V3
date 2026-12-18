package be.kitchensync.planning.service;

import be.kitchensync.planning.client.AuthClient;
import be.kitchensync.planning.client.ProfileView;
import be.kitchensync.planning.client.RecipeClient;
import be.kitchensync.planning.client.RecipeInfo;
import be.kitchensync.planning.client.StockClient;
import be.kitchensync.planning.domain.Meal;
import be.kitchensync.planning.repository.MealRepository;
import be.kitchensync.planning.web.ApiException;
import be.kitchensync.planning.web.dto.MissingItemEntry;
import be.kitchensync.planning.web.dto.MissingItemsResponse;
import org.springframework.stereotype.Service;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;
import java.util.Set;

/**
 * Missing-items (API.md §5, v0.1.34): "ontbreekt er iets voor de
 * geplande week?" — per geplande maaltijd in het 7-daags venster
 * ([from … from+6]) wordt het ingrediënt-tekort berekend tegen de
 * voorraad, en wordt geretourneerd als boodschappenitems.
 *
 * <p>Berekening (contract §5 "Missing-items"):
 * <ul>
 *   <li>vereist = de recept-ingredienten (quantity + unit, v0.1.32);</li>
 *   <li>beschikbaar = som voorraad-items met dezelfde {@code productId}
 *       én matchende unit (case-insensitief; géén omrekening);</li>
 *   <li>tekort = vereist − beschikbaar (nooit &lt;= 0);</li>
 *   <li>{@code customName}-ingredienten (geen productId) zijn niet te
 *       matchen → meegenomen met de ruwe hoeveelheid (liever dubbel
 *       kopen dan tekortkopen);</li>
 *   <li>producten die een profiel vermijdt krijgen
 *       {@code avoidedBy} (alle profielen, niet per aanwezigheid).</li>
 * </ul>
 *
 * <p>Onbereikbare context: {@code strict = true} (POST from-missing)
 * gooit {@code 502 CONTEXT_UNAVAILABLE}; {@code strict = false}
 * (GET preview) retourneert {@code unavailable: true} zodat de app
 * een hint toont i.p.v. "niets ontbreekt". Een {@code 404}
 * (user hoort niet bij het huishouden) gaat <b>altijd</b> door —
 * anti-lek, nooit een 502-equivalent.
 */
@Service
public class MissingItemsService {

    private static final int WEEK_DAYS = 7;
    private static final double TOLERANCE = 0.005; // float-slurp: tekort >= 0.005 telt

    private final MealRepository meals;
    private final AuthClient auth;
    private final RecipeClient recipes;
    private final StockClient stock;

    public MissingItemsService(MealRepository meals,
                               AuthClient auth,
                               RecipeClient recipes,
                               StockClient stock) {
        this.meals = meals;
        this.auth = auth;
        this.recipes = recipes;
        this.stock = stock;
    }

    public MissingItemsResponse compute(String userId, String householdId,
                                        LocalDate from, boolean strict) {
        LocalDate start = normalize(from);
        // Tenancy/anti-lek: het lidmaatschap wordt ALTIJD eerst gevalidateerd —
        // een buitenstaander krijgt 404 (door de auth-service), óók als er
        // geen maaltijden in het venster staan. Zo lek ook een "200 + leeg"
        // niets (bv. of een householdId een plan heeft).
        List<ProfileView> profiles = auth.profiles(userId, householdId);
        List<Meal> planned = meals
                .findByHouseholdIdAndDateBetween(householdId, start, start.plusDays(WEEK_DAYS - 1));
        int mealsCount = planned.size();
        if (planned.isEmpty()) {
            return new MissingItemsResponse(start, 0, List.of(), false);
        }
        try {
            return computeAll(userId, householdId, start, planned, mealsCount, profiles);
        } catch (ApiException e) {
            // Alleen een 502-contextfout mag de preview zachten;
            // een 404 (anti-lek) of andere code gaat door.
            if (!strict && e.getStatus() == 502) {
                return new MissingItemsResponse(start, mealsCount, List.of(), true);
            }
            throw e;
        }
    }

    private MissingItemsResponse computeAll(String userId, String householdId,
                                            LocalDate start, List<Meal> planned,
                                            int mealsCount, List<ProfileView> profiles) {
        List<RecipeInfo> all = recipes.candidates(userId, householdId);
        Map<String, RecipeInfo> byId = new HashMap<>();
        for (RecipeInfo r : all) {
            byId.put(r.id(), r);
        }
        Map<String, String> productNames = recipes.productNames(userId, householdId);
        StockClient.StockResult stockResult = stock.inventory(userId, householdId);
        if (!stockResult.available()) {
            throw new ApiException(502, "CONTEXT_UNAVAILABLE",
                    "De voorraad-service is niet bereikbaar — probeer het later opnieuw.");
        }
        List<StockClient.StockItem> stockItems = stockResult.items();

        // productId → profielen die het vermijden (alle profielen, niet per dag).
        Map<String, Set<String>> avoidedBy = new HashMap<>();
        for (ProfileView p : profiles) {
            for (String pid : p.avoidProductIds()) {
                avoidedBy.computeIfAbsent(pid, k -> new HashSet<>()).add(p.profileId());
            }
        }

        // Stap 1: de TOTAAL vereiste per (product|customName) over álle
        // geplande maaltijden. Eerst sommen, dáárna de voorraad aftrekken —
        // anders telt een gedeelde voorraad (bv. 3 kg kip) per maaltijd dubbel
        // mee en ontstaat er een onterecht tekort.
        Map<String, Agg> aggregated = new LinkedHashMap<>();
        for (Meal meal : planned) {
            RecipeInfo recipe = byId.get(meal.getRecipeId());
            if (recipe == null) {
                // Recept is intussen verwijderd → niet berekenbaar, overslaan.
                continue;
            }
            for (RecipeInfo.Ingredient ing : recipe.ingredients()) {
                double required = ing.quantity();
                if (required <= 0) {
                    continue;
                }
                String name = ing.customName() != null && !ing.customName().isBlank()
                        ? ing.customName().trim()
                        : (ing.productId() != null ? productNames.get(ing.productId()) : null);
                if (name == null) {
                    continue; // Geen naam → niet op te lijsten.
                }
                String unit = ing.unit() != null && !ing.unit().isBlank()
                        ? ing.unit().trim() : null;
                String key;
                if (ing.productId() != null) {
                    key = "p:" + ing.productId();
                } else {
                    // customName zonder productId: niet te matchen met de
                    // voorraad → de ruwe recept-hoeveelheid is het tekort
                    // (zelfde zelfdeveilig-filosofie als de weekmenu-filter).
                    key = "c:" + name.toLowerCase(Locale.ROOT)
                            + "/" + (unit == null ? "" : unit.toLowerCase(Locale.ROOT));
                }
                Agg agg = aggregated.computeIfAbsent(key,
                        k -> new Agg(ing.productId(), name, unit));
                agg.required += required;
                if (ing.productId() != null) {
                    agg.avoidedBy.addAll(avoidedBy.getOrDefault(ing.productId(), Set.of()));
                }
            }
        }

        // Stap 2: per key: tekort = totaal vereist − beschikbaar (één keer).
        List<MissingItemEntry> out = new ArrayList<>();
        for (Agg a : aggregated.values()) {
            double available = a.productId != null
                    ? availableFor(stockItems, a.productId, a.unit)
                    : 0;
            double shortage = round2(a.required - available);
            if (shortage >= TOLERANCE) {
                out.add(new MissingItemEntry(a.name, shortage, a.unit,
                        List.copyOf(a.avoidedBy)));
            }
        }
        out.sort(Comparator.<MissingItemEntry, String>comparing(MissingItemEntry::name,
                String.CASE_INSENSITIVE_ORDER)
                .thenComparing(e -> -e.quantity())); // naam A-Z, dan grootste aantal eerst
        return new MissingItemsResponse(start, mealsCount, List.copyOf(out), false);
    }

    /** Totaal-vereiste van één (product|customName) over alle maaltijden. */
    private static final class Agg {
        final String productId; // null bij customName
        final String name;
        final String unit;
        double required;
        final Set<String> avoidedBy = new HashSet<>();

        Agg(String productId, String name, String unit) {
            this.productId = productId;
            this.name = name;
            this.unit = unit;
        }
    }

    /**Som voorraad-quantity met exacte (productId, unit) match, case-insensitive unit.*/
    static double availableFor(List<StockClient.StockItem> stock, String productId, String unit) {
        double sum = 0;
        for (StockClient.StockItem s : stock) {
            if (!Objects.equals(s.productId(), productId)) {
                continue;
            }
            if (unit == null || s.unit() == null) {
                continue;
            }
            if (!unit.equalsIgnoreCase(s.unit())) {
                continue;
            }
            sum += s.quantity();
        }
        return sum;
    }

    private static double round2(double v) {
        return Math.round(v * 100.0) / 100.0;
    }

    private static LocalDate normalize(LocalDate from) {
        return from != null ? from : WeekMenuService.nextMonday(LocalDate.now());
    }
}
