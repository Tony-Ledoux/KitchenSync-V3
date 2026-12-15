package be.kitchensync.ai.context;

import java.util.List;
import java.util.Map;

/**
 * Huishoudens-context voor recept-generatie (API.md §8, v0.1.26).
 *
 * <p>Gesameld door {@link ContextClient} uit de zusterservices:
 * <ul>
 *   <li><b>auth-service</b> — leden + kindprofielen → de te-
 *       vermijden allergenen en producten (het <i>dieet-profiel</i>);</li>
 *   <li><b>recipe-service</b> — de catalogus-producten (beschikbaar om in
 *       het recept te gebruiken), de namen van bestaande recepten
 *       (om overlap te vermijden) en de productcategorie-masterlist
 *       (zodat een nieuw product een geldige categorie krijgt).</li>
 * </ul>
 *
 * <p>Alles is al opgehaald binnen de tenant van
 * {@code X-Household-Id}/{@code X-User-Id} — de context is dus
 * huishoudens-specifiek en lekt géén andere tenants.
 */
public record HouseholdContext(
        List<ProductInfo> products,
        List<String> recipeNames,
        /** Unie van de allergenen van alle leden + kinderen (EU-14-slugs). */
        List<String> avoidAllergens,
        /**
         * Unie van de te-venijden producten (namen, opgelost uit de
         * catalogus) van alle leden + kinderen.
         */
        List<String> avoidProductNames,
        /** Productcategorie-masterlist: {@code id → naam} (voor de prompt + validatie). */
        Map<String, String> categories,
        /** Allergen-masterlist (EU-14): {@code slug → naam} (prompt + validatie). */
        Map<String, String> allergens
) {
}
