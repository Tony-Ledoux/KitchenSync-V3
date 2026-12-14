package be.kitchensync.ai.web;

/**
 * Body van {@code PUT /ai/settings} (API.md §8, v0.1.21, OWNER):
 * <ul>
 *   <li>{@code baseUrl} — verplicht (OpenAI-compatibel, bv.
 *       {@code https://api.openai.com/v1});</li>
 *   <li>{@code apiKey} — verplicht bij het eerste opslaan; weggelaten bij
 *       een latere wijziging = de bestaande key blijft (de UI stuurt hem
 *       alleen mee als de gebruiker hem wijzigt);</li>
 *   <li>{@code model} — optioneel (uit de {@code GET /ai/models}-lijst);
 *       leeg = wissen.</li>
 * </ul>
 * De tenant-context ({@code X-Household-Id}, {@code X-Household-Role})
 * komt uitsluitend uit de gateway-headers — nooit uit de body (AGENTS.md).
 */
public record SaveSettingsRequest(
        String baseUrl,
        String apiKey,
        String model) {
}
