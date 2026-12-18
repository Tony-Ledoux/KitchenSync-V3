package be.kitchensync.auth.web.dto;

import java.time.Instant;
import java.time.LocalDate;

/** Lid in het overzicht van {@code GET /auth/households/{id}/members} (API.md §3). */
public record MemberDto(
        String userId,
        String email,
        String name,
        String role,
        java.util.List<String> allergens,
        /**
         * Te-venijden producten (product-ids, API.md §3, v0.1.26):
         * zelfde conventie als {@code UserResponse.avoidProducts}
         * (altijd een lijst, ook leeg) — de app en de AI-generatie
         * houden hier rekening mee.
         */
        java.util.List<String> avoidProducts,
        /**
         * Geboortedatum (API.md §3, v0.1.33): zelfde bron als
         * {@code User.birthDate}; {@code null} = niet opgegeven. De
         * planning-service (§5) gebruikt maand/dag voor de
         * verjaardag-bonus van het weekmenu.
         */
        LocalDate birthDate,
        Instant addedAt
) {
}
