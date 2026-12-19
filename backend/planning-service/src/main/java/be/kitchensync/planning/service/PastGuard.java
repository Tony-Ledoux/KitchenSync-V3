package be.kitchensync.planning.service;

import be.kitchensync.planning.web.ApiException;

import java.time.LocalDate;

/**
 * Verleden is alleen-lezen (API.md §5, v0.1.38): op een dag vóór vandaag
 * kan geen maaltijd gepland, gewijzigd of verwijderd worden — wel kan
 * het recept nog beoordeeld worden (recipe-service, API.md §4).
 *
 * <p>Lees-endpoints (weekoverzicht, suggesties, aanwezigheid ophalen)
 * blijven gewoon werken op verleden-dagen — alleen de schrijfwegen
 * (meal-CRUD + weekmenu-apply) worden hier afgeremd.
 */
final class PastGuard {

    private PastGuard() {
    }

    /**
     * Gooit {@code 400 VALIDATION_ERROR} met [message] als [date] in het
     * verleden ligt; geeft anders [date] door.
     */
    static LocalDate requireTodayOrLater(LocalDate date, String message) {
        if (date == null) {
            throw new ApiException(400, "VALIDATION_ERROR",
                    "De invoer is onvolledig of ongeldig.");
        }
        if (date.isBefore(LocalDate.now())) {
            throw new ApiException(400, "VALIDATION_ERROR", message);
        }
        return date;
    }
}
