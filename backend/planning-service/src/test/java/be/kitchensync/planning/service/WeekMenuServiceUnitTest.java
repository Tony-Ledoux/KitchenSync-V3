package be.kitchensync.planning.service;

import be.kitchensync.planning.domain.MealType;
import be.kitchensync.planning.web.ApiException;
import org.junit.jupiter.api.Test;

import java.time.DayOfWeek;
import java.time.LocalDate;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/** Hulp-methode van de weekmenu-motor (API.md §5, v0.1.33). */
class WeekMenuServiceUnitTest {

    @Test
    void nextMondayVanVandaag() {
        // 2026-06-08 is een maandag; 2026-06-09 t/m 2026-06-14 leiden naar 2026-06-15.
        assertThat(WeekMenuService.nextMonday(LocalDate.of(2026, 6, 8)))
                .isEqualTo(LocalDate.of(2026, 6, 8));
        assertThat(WeekMenuService.nextMonday(LocalDate.of(2026, 6, 9)))
                .isEqualTo(LocalDate.of(2026, 6, 15));
        assertThat(WeekMenuService.nextMonday(LocalDate.of(2026, 6, 14)))
                .isEqualTo(LocalDate.of(2026, 6, 15));
    }

    @Test
    void nextMondayIsAltijdEenMaandag() {
        for (int d = 1; d <= 28; d++) {
            assertThat(WeekMenuService.nextMonday(LocalDate.of(2026, 6, d))
                    .getDayOfWeek()).isEqualTo(DayOfWeek.MONDAY);
        }
    }

    @Test
    void parseTypeAccepteertMainEnDessertCaseInsensitive() {
        assertThat(WeekMenuService.parseType("MAIN")).isEqualTo(MealType.MAIN);
        assertThat(WeekMenuService.parseType("main")).isEqualTo(MealType.MAIN);
        assertThat(WeekMenuService.parseType(" DESSERT ")).isEqualTo(MealType.DESSERT);
    }

    @Test
    void parseTypeWeigertOnbekendEnOntbrekend() {
        assertThatThrownBy(() -> WeekMenuService.parseType("SNACK"))
                .isInstanceOf(ApiException.class);
        assertThatThrownBy(() -> WeekMenuService.parseType(null))
                .isInstanceOf(ApiException.class);
    }
}
