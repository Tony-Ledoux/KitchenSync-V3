package be.kitchensync.ai.web;

import be.kitchensync.ai.service.RecipeGenerationService;
import be.kitchensync.ai.web.dto.GenerateRecipeRequest;
import be.kitchensync.ai.web.dto.RecipeProposal;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * AI-receptgeneratie (API.md §8, v0.1.26):
 * {@code POST /ai/generate-recipe}.
 *
 * <p>Tenant-context komt uitsluitend uit de gateway-headers
 * ({@code X-User-Id}, {@code X-Household-Id}) — de body bevat géén
 * huishouden-id (AGENTS.md). Elks lid mag genereren (lees-achtige actie,
 * niets wordt bewaard).
 *
 * <p><b>Alleen een voorstel</b>: de app toont het resultaat en pas na
 * expliciete goedkeuring wordt het opgeslagen via
 * {@code POST /recipes} (API.md §4) — eventueel na het aanmaken van
 * voorgestelde nieuwe producten via {@code POST /recipes/products}.
 *
 * <p>Fouten (API.md §1.1):
 * <ul>
 *   <li>{@code 400 LLM_CONFIG_MISSING} — geen AI-instelling voor dit huishouden;</li>
 *   <li>{@code 400 VALIDATION_ERROR} — ongeldige request-velden;</li>
 *   <li>{@code 502 CONTEXT_UNAVAILABLE} — zusterservices onbereikbaar;</li>
 *   <li>{@code 502 LLM_UPSTREAM_ERROR} — provider-fout / onbereikbaar;</li>
 *   <li>{@code 502 LLM_RESPONSE_INVALID} — antwoord onherkenbaar of bevat
 *       een te-voorkomend allergeen (geen automatische fix: veilig weigeren).</li>
 * </ul>
 */
@RestController
@RequestMapping("/ai")
public class GenerateRecipeController {

    private final RecipeGenerationService service;

    public GenerateRecipeController(RecipeGenerationService service) {
        this.service = service;
    }

    /** Elks lid: genereer EEN recept-voorstel (niet bewaard). */
    @PostMapping("/generate-recipe")
    public RecipeProposal generate(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @Valid @RequestBody GenerateRecipeRequest req) {
        return service.generate(userId, householdId, req);
    }
}
