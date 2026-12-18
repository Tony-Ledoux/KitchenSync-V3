package be.kitchensync.ai.service;

import be.kitchensync.ai.domain.AiSettings;
import be.kitchensync.ai.llm.LlmClient;
import be.kitchensync.ai.menu.InternalMenu;
import be.kitchensync.ai.menu.PlanningMenuClient;
import be.kitchensync.ai.repository.AiSettingsRepository;
import be.kitchensync.ai.security.AiKeyCipher;
import be.kitchensync.ai.web.ApiException;
import be.kitchensync.ai.web.RequestCancellation;
import be.kitchensync.ai.web.dto.MenuProposal;
import be.kitchensync.ai.web.dto.SuggestMenuRequest;
import org.springframework.stereotype.Service;

import java.util.concurrent.CompletableFuture;

/**
 * AI-weekmenu (API.md §8, v0.1.33): {@code POST /ai/suggest-menu}.
 *
 * <p>Workflow (per aanroep, alles binnen de tenant van de gateway-headers):
 * <ol>
 *   <li>de LLM-instelling van <b>dit</b> huishouden ophalen
 *       ({@code LLM_CONFIG_MISSING} als ontbreekt);</li>
 *   <li>de <b>deterministische planning-motor</b> opvragen
 *       ({@link PlanningMenuClient} → planning-service
 *       {@code POST /internal/week-menu}) — die levert per dag de veilige,
 *       gescorede kandidatenlijsten (strikt-gefilterd op allergenen +
 *       te-voorkomende producten van de aanwezigen, met verjaardag-×2 en
 *       {@code birthdayAbsent}); falen → {@code 502 CONTEXT_UNAVAILABLE};</li>
 *   <li>één chat-completion aan de provider: de LLM rangschikt
 *       <b>alleen</b> onder die veilige opties en geeft per dag een
 *       {@code reason} (de key reist alleen in de {@code Authorization}-
 *       header, API.md §8);</li>
 *   <li>het antwoord parsen en <b>valideren</b> tegen de veilige lijsten —
 *       een hallucineerde/vergeten recipeId valt terug op de best
 *       beoordeelde optie van die dag ({@link MenuProposalParser}).</li>
 * </ol>
 *
 * <p>De uitkomst is <b>uitsluitend een voorstel</b>: deze service bewaart
 * niets (de app {@code apply}-t via {@code POST /planning/week-menu/apply},
 * API.md §5).
 *
 * <p>Verantwoordelijkheden zijn per SRP gescheiden:
 * {@link PlanningMenuClient} haalt de veilige basis op,
 * {@link MenuPromptBuilder} bouwt de prompts, {@link MenuProposalParser}
 * parseert en valideert; deze klasse orkestreert alleen.
 */
@Service
public class MenuSuggestionService {

    private final PlanningMenuClient planning;
    private final AiSettingsRepository settings;
    private final AiKeyCipher cipher;
    private final LlmClient llm;

    public MenuSuggestionService(PlanningMenuClient planning,
                                 AiSettingsRepository settings,
                                 AiKeyCipher cipher,
                                 LlmClient llm) {
        this.planning = planning;
        this.settings = settings;
        this.cipher = cipher;
        this.llm = llm;
    }

    /**
     * {@code POST /ai/suggest-menu} (elk lid van het huishouden).
     *
     * <p>De snelle stappen (instelling, key, planning-service) gooien direct
     * op; de LLM-stap is asynchroom en volgt de {@code cancellation} — de
     * controller koppelt die aan de client-abort, zodat de provider-call
     * stopt zodra de app "Annuleer" heeft gedrukt.
     */
    public CompletableFuture<MenuProposal> suggest(
            String userId, String householdId,
            SuggestMenuRequest req, RequestCancellation cancellation) {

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

        // Veilige basis van de planning-service (synchron; 502 bij falen).
        InternalMenu menu = planning.weekMenu(userId, householdId, req == null ? null : req.from());

        return llm.chat(row.getBaseUrl(), apiKey, row.getModel(),
                MenuPromptBuilder.buildSystemPrompt(), MenuPromptBuilder.buildUserPrompt(menu),
                cancellation)
                .thenApply(raw -> MenuProposalParser.parse(raw, menu));
    }
}
