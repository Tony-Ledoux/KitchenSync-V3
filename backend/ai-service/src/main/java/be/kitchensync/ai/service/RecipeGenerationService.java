package be.kitchensync.ai.service;

import be.kitchensync.ai.context.ContextClient;
import be.kitchensync.ai.context.HouseholdContext;
import be.kitchensync.ai.domain.AiSettings;
import be.kitchensync.ai.llm.LlmClient;
import be.kitchensync.ai.repository.AiSettingsRepository;
import be.kitchensync.ai.security.AiKeyCipher;
import be.kitchensync.ai.web.ApiException;
import be.kitchensync.ai.web.RequestCancellation;
import be.kitchensync.ai.web.dto.GenerateRecipeRequest;
import be.kitchensync.ai.web.dto.RecipeProposal;
import org.springframework.stereotype.Service;

import java.util.concurrent.CompletableFuture;

/**
 * AI-receptgeneratie (API.md §8, v0.1.26): {@code POST /ai/generate-recipe}.
 *
 * <p>Workflow (per aanroep, alles binnen de tenant van de gateway-headers):
 * <ol>
 *   <li>de LLM-instelling van <b>dit</b> huishouden ophalen
 *       ({@code LLM_CONFIG_MISSING} als ontbreekt);</li>
 *   <li>de huishoudens-context ophalen uit de zusterservices
 *       ({@link ContextClient}): producten, recept-namen (overlap),
 *       categorieën, allergenen <b>én</b> de te-voorkomende allergenen +
 *       producten van alle leden en kinderen (API.md §3);</li>
 *   <li>één chat-completion aan de provider (de key reist alleen in de
 *       {@code Authorization}-header, API.md §8);</li>
 *   <li>het JSON-antwoord parsen en <b>valideren</b> — waaronder de
 *       allergenen-check: een recept dat een te-voorkomend allergeen bevat
 *       wordt <b>geweigerd</b> ({@code 502 LLM_RESPONSE_INVALID}), niet
 *       gefixt — de app mag niets bewaren wat onveilig kan zijn.</li>
 * </ol>
 *
 * <p>De uitkomst is <b>uitsluitend een voorstel</b>: deze service bewaart
 * niets (API.md §8: "de gebruiker moet dit eerst goedkeuren").
 *
 * <p>Verantwoordelijkheden zijn per SRP gescheiden:
 * {@link PromptBuilder} bouwt de prompts, {@link ProposalParser} parseert en
 * valideert het LLM-antwoord; deze klasse orkestreert alleen de aanroep.
 */
@Service
public class RecipeGenerationService {

    private final ContextClient contextClient;
    private final AiSettingsRepository settings;
    private final AiKeyCipher cipher;
    private final LlmClient llm;

    public RecipeGenerationService(ContextClient contextClient,
                                   AiSettingsRepository settings,
                                   AiKeyCipher cipher,
                                   LlmClient llm) {
        this.contextClient = contextClient;
        this.settings = settings;
        this.cipher = cipher;
        this.llm = llm;
    }

    /**
     * {@code POST /ai/generate-recipe} (elk lid van het huishouden).
     *
     * <p>De snelle, synchrone stappen (instelling, key, context) gooien
     * direct op; de LLM-stap is asynchroom en volgt de
     * {@code cancellation} — de controller koppelt die aan de
     * client-abort, zodat de provider-call stopt zodra de app "Annuleer"
     * heeft gedrukt.
     */
    public CompletableFuture<RecipeProposal> generate(String userId, String householdId,
                                                       GenerateRecipeRequest req,
                                                       RequestCancellation cancellation) {
        AiSettings row = settings.findById(householdId)
                .orElseThrow(() -> new ApiException(400, "LLM_CONFIG_MISSING",
                        "Dit huishouden heeft nog geen AI-instelling — de eigenaar moet eerst "
                                + "de LLM-base URL en API-key invullen bij de instellingen."));
        String apiKey;
        try {
            apiKey = cipher.decrypt(row.getApiKeyEnc());
        } catch (RuntimeException e) {
            throw new ApiException(400, "LLM_CONFIG_MISSING",
                    "De opgeslagen API-key is niet (meer) leesbaar — de eigenaar moet de "
                            + "AI-instelling opnieuw opslaan.");
        }

        HouseholdContext ctx = contextClient.fetch(userId, householdId);
        return llm.chat(row.getBaseUrl(), apiKey, row.getModel(),
                PromptBuilder.buildSystemPrompt(), PromptBuilder.buildUserPrompt(req, ctx),
                cancellation)
                .thenApply(raw -> ProposalParser.parseProposal(raw, ctx));
    }
}
