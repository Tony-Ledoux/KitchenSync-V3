package be.kitchensync.planning.service;

import lombok.RequiredArgsConstructor;
import be.kitchensync.planning.client.AuthClient;
import be.kitchensync.planning.client.ProfileView;
import be.kitchensync.planning.client.RecipeClient;
import be.kitchensync.planning.domain.DayPresence;
import be.kitchensync.planning.domain.Meal;
import be.kitchensync.planning.domain.MealType;
import be.kitchensync.planning.repository.DayPresenceRepository;
import be.kitchensync.planning.repository.MealRepository;
import be.kitchensync.planning.web.ApiException;
import be.kitchensync.planning.web.dto.MealDto;
import be.kitchensync.planning.web.dto.WeekDayDto;
import be.kitchensync.planning.web.dto.WeekResponse;
import org.springframework.stereotype.Service;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;

/**
 * Maaltijden (hoofd + dessert) per dag + het weekoverzicht
 * (API.md §5, v0.1.33). Tenancy overal: elke query/actie is
 * per {@code householdId} uit de gateway-header — buiten-je-tenant
 * = 404.
 */
@Service
@RequiredArgsConstructor
public class MealService {

    private final MealRepository meals;
    private final DayPresenceRepository presence;
    private final RecipeClient recipes;
    private final AuthClient auth;


    /**
     * {@code POST /planning/meals}: maaltijd plannen. Verleden is
     * alleen-lezen (v0.1.38): een datum vóór vandaag → {@code 400}.
     */
    public MealDto create(String userId, String householdId, LocalDate date,
                          String recipeId, MealType type) {
        if (date == null || type == null) {
            throw new ApiException(400, "VALIDATION_ERROR", "De invoer is onvolledig of ongeldig.");
        }
        PastGuard.requireTodayOrLater(date,
                "Je kan geen maaltijd plannen in het verleden — die dag is alleen-lezen.");
        String name = recipes.requireRecipeName(userId, householdId, recipeId.trim());
        if (meals.existsByHouseholdIdAndDateAndType(householdId, date, type)) {
            throw new ApiException(409, "CONFLICT", "Er staat al een maaltijd van dat type op die dag.");
        }
        Meal meal = new Meal(UUID.randomUUID().toString(), householdId, date,
                recipeId.trim(), name, type);
        return MealDto.from(meals.save(meal));
    }

    /**
     * {@code PATCH /planning/meals/{id}}: dag verplaatsen en/of recept
     * wijzigen. Verleden is alleen-lezen (v0.1.38): een maaltijd op een
     * dag vóór vandaag kan niet meer gewijzigd worden, en verplaatsen naar
     * een verleden-dag niet — allebei {@code 400}.
     */
    public MealDto patch(String userId, String householdId, String mealId,
                         LocalDate newDate, String newRecipeId) {
        Meal meal = find(householdId, mealId);
        LocalDate finalDate = newDate != null ? newDate : meal.getDate();
        PastGuard.requireTodayOrLater(finalDate,
                "Je kan een maaltijd uit het verleden niet meer wijzigen — die dag is alleen-lezen.");
        boolean changed = false;
        if (newDate != null && !newDate.equals(meal.getDate())) {
            meal.setDate(newDate);
            changed = true;
        }
        if (newRecipeId != null && !newRecipeId.isBlank()
                && !newRecipeId.trim().equals(meal.getRecipeId())) {
            String name = recipes.requireRecipeName(userId, householdId, newRecipeId.trim());
            meal.setRecipeId(newRecipeId.trim());
            meal.setRecipeSnapshotName(name);
            changed = true;
        }
        if (!changed) {
            return MealDto.from(meal);
        }
        meals.findByHouseholdIdAndDateAndType(householdId, meal.getDate(), meal.getType())
                .filter(existing -> !existing.getId().equals(meal.getId()))
                .ifPresent(existing -> {
                    throw new ApiException(409, "CONFLICT",
                            "Er staat al een maaltijd van dat type op die dag.");
                });
        return MealDto.from(meals.save(meal));
    }

    /**
     * {@code DELETE /planning/meals/{id}}: verwijderen. Verleden is
     * alleen-lezen (v0.1.38): een maaltijd op een dag vóór vandaag kan
     * niet meer verwijderd worden — {@code 400}.
     */
    public void delete(String householdId, String mealId) {
        Meal meal = find(householdId, mealId);
        PastGuard.requireTodayOrLater(meal.getDate(),
                "Je kan een maaltijd uit het verleden niet meer verwijderen — die dag is alleen-lezen.");
        meals.delete(meal);
    }

    /**
     * {@code GET /planning/week}: 7 dagen vanaf {@code from} met de
     * geplande maaltijden, verjaardagen en aanwezigheid per dag.
     */
    public WeekResponse week(String userId, String householdId, LocalDate from) {
        LocalDate start = from != null ? from : WeekMenuService.nextMonday(LocalDate.now());
        LocalDate end = start.plusDays(6);
        List<ProfileView> profiles = auth.profiles(userId, householdId);

        Map<DayKey, Meal> byDayAndType = meals
                .findByHouseholdIdAndDateBetween(householdId, start, end)
                .stream()
                .collect(Collectors.toMap(
                        m -> new DayKey(m.getDate(), m.getType()),
                        m -> m,
                        (a, b) -> a));

        List<WeekDayDto> days = new ArrayList<>();
        for (int i = 0; i < 7; i++) {
            LocalDate day = start.plusDays(i);
            List<String> absent = presence.findByHouseholdIdAndDate(householdId, day)
                    .map(DayPresence::getAbsentProfileIds)
                    .orElse(List.of());
            Set<String> absentSet = new HashSet<>(absent);
            List<String> present = profiles.stream()
                    .map(ProfileView::profileId)
                    .filter(id -> !absentSet.contains(id))
                    .toList();
            List<String> birthday = profiles.stream()
                    .filter(p -> p.birthDate() != null
                            && p.birthDate().getMonthValue() == day.getMonthValue()
                            && p.birthDate().getDayOfMonth() == day.getDayOfMonth())
                    .map(ProfileView::profileId)
                    .toList();
            boolean birthdayAbsent = birthday.stream().anyMatch(absentSet::contains);
            MealDto main = mealDto(byDayAndType, day, MealType.MAIN);
            MealDto dessert = mealDto(byDayAndType, day, MealType.DESSERT);
            days.add(new WeekDayDto(day, main, dessert, birthday,
                    birthdayAbsent, present, List.copyOf(absent)));
        }
        return new WeekResponse(start, days);
    }

    private static MealDto mealDto(Map<DayKey, Meal> map, LocalDate day, MealType type) {
        Meal m = map.get(new DayKey(day, type));
        return m == null ? null : MealDto.from(m);
    }

    private record DayKey(LocalDate date, MealType type) {
    }

    private Meal find(String householdId, String mealId) {
        if (mealId == null || !meals.existsByIdAndHouseholdId(mealId, householdId)) {
            throw new ApiException(404, "RESOURCE_NOT_FOUND",
                    "Die maaltijd bestaat niet in dit huishouden.");
        }
        return meals.findById(mealId)
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Die maaltijd bestaat niet in dit huishouden."));
    }
}
