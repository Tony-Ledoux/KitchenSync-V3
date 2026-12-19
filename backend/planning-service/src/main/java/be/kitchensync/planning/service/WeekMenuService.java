package be.kitchensync.planning.service;

import be.kitchensync.planning.client.AuthClient;
import be.kitchensync.planning.client.ProfileView;
import be.kitchensync.planning.client.Rating;
import be.kitchensync.planning.client.RecipeClient;
import be.kitchensync.planning.client.RecipeInfo;
import be.kitchensync.planning.domain.DayPresence;
import be.kitchensync.planning.domain.Meal;
import be.kitchensync.planning.domain.MealType;
import be.kitchensync.planning.repository.DayPresenceRepository;
import be.kitchensync.planning.repository.MealRepository;
import be.kitchensync.planning.web.ApiException;
import be.kitchensync.planning.web.dto.ApplyMealEntry;
import be.kitchensync.planning.web.dto.ApplyWeekMenuResponse;
import be.kitchensync.planning.web.dto.InternalMenuDay;
import be.kitchensync.planning.web.dto.InternalMenuResponse;
import be.kitchensync.planning.web.dto.MealDto;
import be.kitchensync.planning.web.dto.RankedRecipe;
import be.kitchensync.planning.web.dto.WeekMenuDay;
import be.kitchensync.planning.web.dto.WeekMenuProposal;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.DayOfWeek;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

/**
 * De deterministische weekmenu-motor (API.md §5, v0.1.33) — AI-vrij,
 * veiligheids-voór-keur.
 *
 * <ol>
 *   <li>kandidaten = recepten van het huishouden + globale catalogus;</li>
 *   <li>strikte veiligheidsfilter per dag op de <b>aanwezige</b> profielen
 *       (allergenen + te-voorkomende producten);</li>
 *   <li>scoring = gewogen rating-gemiddelde van de aanwezigen
 *       (verjaardag ×2, config {@code planning.birthday-weight});</li>
 *   <li>variëteit: reeds in de week gepland recept wordt beboet
 *       ({@code planning.variety-penalty}) zodat geen 7× hetzelfde;</li>
 *   <li>dessert alleen op een dag met minstens één verjaardag
 *       (categorie {@code desserts-gebak}); jarige afwezig →
 *       {@code birthdayAbsent: true} (de app vraagt "alsnog een dessert?");</li>
 *   <li>geen veilig recept → {@code main: null} + warning met de reden.</li>
 * </ol>
 */
@Service
public class WeekMenuService {

    private static final int WEEK_DAYS = 7;

    private final AuthClient auth;
    private final RecipeClient recipes;
    private final DayPresenceRepository presence;
    private final MealRepository meals;
    private final SafetyService safety;
    private final MenuScoringService scoring;
    private final double varietyPenalty;

    public WeekMenuService(
            AuthClient auth,
            RecipeClient recipes,
            DayPresenceRepository presence,
            MealRepository meals,
            @Value("${planning.birthday-weight:2}") int birthdayWeight,
            @Value("${planning.variety-penalty:3}") double varietyPenalty) {
        this.auth = auth;
        this.recipes = recipes;
        this.presence = presence;
        this.meals = meals;
        this.safety = new SafetyService();
        this.scoring = new MenuScoringService(birthdayWeight);
        this.varietyPenalty = Math.max(0, varietyPenalty);
    }

    /** De volledige context voor één aanvraag (elke call = 502 bij falen). */
    public MenuContext context(String userId, String householdId) {
        List<ProfileView> profiles = auth.profiles(userId, householdId);
        List<RecipeInfo> recipesList = recipes.candidates(userId, householdId);
        Map<String, Set<String>> allergens = recipes.productAllergens(userId, householdId);
        Map<String, List<Rating>> ratings = new LinkedHashMap<>();
        for (RecipeInfo r : recipesList) {
            ratings.put(r.id(), recipes.ratings(userId, householdId, r.id()));
        }
        return new MenuContext(profiles, recipesList, allergens, ratings);
    }

    // ── Deterministisch weekmenu-voorstel (POST /planning/week-menu) ────

    public WeekMenuProposal propose(String userId, String householdId, LocalDate from) {
        LocalDate start = normalize(from);
        MenuContext ctx = context(userId, householdId);

        // safe/excluded = unie over ALLE profielen (stricte filter,
        // ongeacht aanwezigheid die dag — de meest restrictieve lens).
        List<RecipeInfo> safeAll = ctx.recipes().stream()
                .filter(r -> safety.isSafe(r, ctx.profiles(), ctx.productAllergens()))
                .toList();

        Map<String, Integer> used = new HashMap<>();
        List<WeekMenuDay> days = new ArrayList<>();
        for (int i = 0; i < WEEK_DAYS; i++) {
            LocalDate day = start.plusDays(i);
            List<String> absent = absentIds(householdId, day);
            List<ProfileView> present = presentProfiles(ctx, absent);
            List<String> birthday = birthdayProfileIds(ctx, day);
            boolean birthdayAbsent = birthday.stream().anyMatch(absent::contains);

            List<RankedRecipe> mains = rankDay(ctx, day, MealType.MAIN, present, birthday, used);
            RankedRecipe main = mains.isEmpty() ? null : mains.get(0);
            List<String> warnings = new ArrayList<>();
            if (main == null) {
                warnings.add("Geen veilig hoofdgerecht voor die dag — de strikte filter "
                        + "(allergenen + te-voorkomende producten van de aanwezigen) "
                        + "laat geen recept over. Gebruik 'recept genereren' of pas het "
                        + "aanwezigheids-/profieloverzicht aan.");
            } else {
                used.merge(main.recipeId(), 1, Integer::sum);
            }

            RankedRecipe dessert = null;
            if (!birthday.isEmpty()) {
                // Alleen op een verjaardagsdag (v0.1.33-afspraken): de
                // server stelt altijd een dessert voor; jarige afwezig =
                // birthdayAbsent → de app vraagt "alsnog een dessert?".
                List<RankedRecipe> desserts =
                        rankDay(ctx, day, MealType.DESSERT, present, birthday, used);
                dessert = desserts.isEmpty() ? null : desserts.get(0);
                if (dessert != null) {
                    used.merge(dessert.recipeId(), 1, Integer::sum);
                }
            }

            days.add(new WeekMenuDay(day, birthday, birthdayAbsent, main, dessert, warnings));
        }
        return new WeekMenuProposal(
                start,
                safeAll.size(),
                ctx.recipes().size() - safeAll.size(),
                days);
    }

    // ── Intern: per-dag kandidatenlijsten (POST /internal/week-menu) ─────

    public InternalMenuResponse internalMenu(String userId, String householdId, LocalDate from) {
        LocalDate start = normalize(from);
        MenuContext ctx = context(userId, householdId);
        // Zelfde safe/excluded-begrip als propose() (unie over ALLE
        // profielen) — de ai-service vult ze 1-op-1 in haar
        // WeekMenuProposal-retour (API.md §8).
        long safeAll = ctx.recipes().stream()
                .filter(r -> safety.isSafe(r, ctx.profiles(), ctx.productAllergens()))
                .count();
        List<InternalMenuDay> days = new ArrayList<>();
        for (int i = 0; i < WEEK_DAYS; i++) {
            LocalDate day = start.plusDays(i);
            List<String> absent = absentIds(householdId, day);
            List<ProfileView> present = presentProfiles(ctx, absent);
            List<String> birthday = birthdayProfileIds(ctx, day);
            boolean birthdayAbsent = birthday.stream().anyMatch(absent::contains);
            // Geen variëteit-penalty hier: de LLM kiest per dag zelf,
            // de volledige lijst mag gerangschikt gegeven worden.
            List<RankedRecipe> mains =
                    rankDay(ctx, day, MealType.MAIN, present, birthday, Map.of());
            List<RankedRecipe> desserts =
                    rankDay(ctx, day, MealType.DESSERT, present, birthday, Map.of());
            days.add(new InternalMenuDay(
                    day,
                    birthday,
                    birthdayAbsent,
                    present.stream().map(ProfileView::profileId).toList(),
                    absent,
                    mains,
                    desserts));
        }
        return new InternalMenuResponse(
                start, safeAll, ctx.recipes().size() - safeAll, days);
    }

    // ── Suggesties (GET /planning/suggestions — één dag, picker) ─────────

    public List<RankedRecipe> suggestions(String userId, String householdId,
                                          LocalDate day, MealType type) {
        MenuContext ctx = context(userId, householdId);
        List<String> absent = absentIds(householdId, day);
        List<ProfileView> present = presentProfiles(ctx, absent);
        List<String> birthday = birthdayProfileIds(ctx, day);
        return rankDay(ctx, day, type, present, birthday, Map.of());
    }

    // ── Apply (POST /planning/week-menu/apply) ───────────────────────────

    /**
     * Het 7-daags venster {@code [from … from+6]} <b>atoom</b> vervangen
     * door de meegegeven maaltijden (bestaande maaltijden in het venster
     * worden eerst verwijderd). Alle recept-ids worden vóór het
     * verwijderen gevalideerd — één {@code 404} = niets gewijzigd.
     */
    @Transactional
    public ApplyWeekMenuResponse apply(String userId, String householdId,
                                       LocalDate from, List<ApplyMealEntry> entries) {
        if (from == null) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "De invoer is onvolledig of ongeldig.");
        }
        // Verleden is alleen-lezen (v0.1.38): het venster mag niet beginnen
        // vóór vandaag — dan zou het verleden gewijzigd worden.
        PastGuard.requireTodayOrLater(from,
                "Je kan een weekmenu niet toepassen op een venster in het verleden — die dagen zijn alleen-lezen.");
        LocalDate end = from.plusDays(WEEK_DAYS - 1);

        // 1) Valideer alles vóór wijzigen (één 404 = niets gewijzigd).
        List<Meal> toSave = new ArrayList<>();
        Set<String> seen = new HashSet<>();
        for (ApplyMealEntry e : entries) {
            LocalDate day = e.date();
            String recipeId = e.recipeId() == null ? "" : e.recipeId().trim();
            MealType type = parseType(e.type());
            if (day == null || recipeId.isEmpty()) {
                throw new ApiException(400, "VALIDATION_ERROR",
                        "Elke maaltijd heeft een dag en een recept nodig.");
            }
            if (day.isBefore(from) || day.isAfter(end)) {
                throw new ApiException(400, "VALIDATION_ERROR",
                        "Dag " + day + " ligt buiten het weekmenu-venster (" + from + " t.e.m. " + end + ").");
            }
            String key = day + "|" + type;
            if (!seen.add(key)) {
                throw new ApiException(409, "CONFLICT",
                        "Twee maaltijden van hetzelfde type op dezelfde dag in het voorstel.");
            }
            String name = recipes.requireRecipeName(userId, householdId, recipeId);
            toSave.add(new Meal(UUID.randomUUID().toString(), householdId, day,
                    recipeId, name, type));
        }

        // 2) Venster atoom vervangen.
        meals.deleteByHouseholdIdAndDateBetween(householdId, from, end);
        List<Meal> saved = meals.saveAll(toSave);
        List<MealDto> out = new ArrayList<>();
        for (Meal m : saved) {
            out.add(MealDto.from(m));
        }
        out.sort(Comparator.comparing(MealDto::date).thenComparing(MealDto::type));
        return new ApplyWeekMenuResponse(from, out);
    }

    // ── Helpers ──────────────────────────────────────────────────────────

    private List<RankedRecipe> rankDay(MenuContext ctx, LocalDate day, MealType type,
                                       List<ProfileView> present, List<String> birthdayIds,
                                       Map<String, Integer> used) {
        boolean isDessert = type == MealType.DESSERT;
        List<RecipeInfo> candidates = ctx.recipes().stream()
                .filter(r -> isDessert
                        ? MenuContext.DESSERT_CATEGORY.equals(r.category())
                        : !MenuContext.DESSERT_CATEGORY.equals(r.category()))
                .filter(r -> safety.isSafe(r, present, ctx.productAllergens()))
                .toList();

        Set<String> birthdayPresent = new HashSet<>(birthdayIds);
        birthdayPresent.retainAll(present.stream().map(ProfileView::profileId).toList());

        List<RankedRecipe> out = new ArrayList<>();
        for (RecipeInfo r : candidates) {
            Double score = scoring.score(
                    ctx.ratings().getOrDefault(r.id(), List.of()), present, birthdayPresent);
            List<String> warnings = new ArrayList<>();
            if (safety.hasUnverifiableIngredients(r)) {
                warnings.add("Bevat ingredienten die niet controleerbaar zijn op "
                        + "allergenen (geen product-id in de catalogus).");
            }
            out.add(new RankedRecipe(r.id(), r.name(), score, warnings));
        }
        out.sort(Comparator
                .comparingDouble((RankedRecipe m) -> effective(m, used)).reversed()
                .thenComparing(RankedRecipe::name)
                .thenComparing(RankedRecipe::recipeId));
        return out;
    }

    /** Score (null = 0, neutraal) minus variëteit-boete per algeplande keer. */
    private double effective(RankedRecipe m, Map<String, Integer> used) {
        double base = m.score() == null ? 0 : m.score();
        return base - used.getOrDefault(m.recipeId(), 0) * varietyPenalty;
    }

    private List<String> absentIds(String householdId, LocalDate day) {
        return presence.findByHouseholdIdAndDate(householdId, day)
                .map(DayPresence::getAbsentProfileIds)
                .orElse(List.of());
    }

    private List<ProfileView> presentProfiles(MenuContext ctx, List<String> absent) {
        if (absent.isEmpty()) {
            return ctx.profiles();
        }
        Set<String> absentSet = new HashSet<>(absent);
        return ctx.profiles().stream()
                .filter(p -> !absentSet.contains(p.profileId()))
                .toList();
    }

    private List<String> birthdayProfileIds(MenuContext ctx, LocalDate day) {
        List<String> out = new ArrayList<>();
        for (ProfileView p : ctx.profiles()) {
            if (p.birthDate() != null
                    && p.birthDate().getMonthValue() == day.getMonthValue()
                    && p.birthDate().getDayOfMonth() == day.getDayOfMonth()) {
                out.add(p.profileId());
            }
        }
        return List.copyOf(out);
    }

    static LocalDate nextMonday(LocalDate today) {
        LocalDate d = today;
        while (d.getDayOfWeek() != DayOfWeek.MONDAY) {
            d = d.plusDays(1);
        }
        return d;
    }

    private static LocalDate normalize(LocalDate from) {
        return from != null ? from : nextMonday(LocalDate.now());
    }

    public static MealType parseType(String type) {
        if (type == null) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "Het type (MAIN of DESSERT) is verplicht.");
        }
        try {
            return MealType.valueOf(type.trim().toUpperCase(Locale.ROOT));
        } catch (IllegalArgumentException e) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "Het type moet MAIN of DESSERT zijn.");
        }
    }
}
