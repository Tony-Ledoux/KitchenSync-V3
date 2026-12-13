package be.kitchensync.auth.web.dto;

import java.util.List;

/**
 * `PATCH /auth/me` — alleen opgegeven velden worden gewijzigd.
 *
 * <p><b>E-mail wijzigen zit hier níét meer in</b> (v0.1.13): een
 * e-mailadreswijziging gaat uitsluitend via de verificatie-flow
 * ({@code POST /auth/me/email-change} → code/link in de e-mail →
 * {@code POST /auth/email-change/confirm}). Een meegestuurde
 * {@code email} wordt genegeerd.
 *
 * <p>`birthDate` volgt de zelfde tri-state-conventie als {@code name}/
 * {@code avatarRef}: {@code null} = ongewijzigd, {@code ""} (leeg) = wissen,
 * anders een ISO-datum {@code YYYY-MM-DD} (ongeldige datum → {@code 400
 * VALIDATION_ERROR}).
 */
public record PatchMeRequest(
        String name,
        String avatarRef,
        List<AllergenDto> allergens,
        String birthDate
) {
}
