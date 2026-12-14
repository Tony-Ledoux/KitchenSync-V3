package be.kitchensync.ai.web;

import be.kitchensync.ai.llm.ModelDto;
import be.kitchensync.ai.service.AiSettingsService;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

/**
 * AI-instellingen + model-lijst van het actieve huishouden
 * (API.md §8, v0.1.21). De tenant-context komt uitsluitend uit de
 * gateway-headers ({@code X-User-Id}, {@code X-Household-Id},
 * {@code X-Household-Role}) — nooit uit de body (AGENTS.md).
 *
 * <p>Rollen (API.md §2.3: de backend beslist, de UI toont ze):
 * <ul>
 *   <li>elk lid: {@code GET /ai/settings}, {@code GET /ai/models};</li>
 *   <li>OWNER: {@code PUT /ai/settings} (beheren), {@code DELETE /ai/settings}.</li>
 * </ul>
 * De API-key reist nooit naar de client: {@code keyPreview} (laatste 4
 * tekens) is de maximale onthulling (API.md §8).
 */
@RestController
@RequestMapping("/ai")
public class AiSettingsController {

    private final AiSettingsService service;

    public AiSettingsController(AiSettingsService service) {
        this.service = service;
    }

    /** Ingesteld? + baseUrl/model/keyPreview (elk lid van het huishouden). */
    @GetMapping("/settings")
    public AiSettingsView settings(@RequestHeader("X-User-Id") String userId,
                                   @RequestHeader("X-Household-Id") String householdId) {
        return service.view(householdId);
    }

    /** OWNER: instelling (op)slaan; {@code apiKey} alleen mee bij wijziging. */
    @PutMapping("/settings")
    public AiSettingsView save(@RequestHeader("X-User-Id") String userId,
                               @RequestHeader("X-Household-Id") String householdId,
                               @RequestHeader("X-Household-Role") String role,
                               @RequestBody SaveSettingsRequest req) {
        return service.save(householdId, role, req);
    }

    /** OWNER: instelling (incl. opgeslagen key) definitief wissen. */
    @DeleteMapping("/settings")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void delete(@RequestHeader("X-User-Id") String userId,
                       @RequestHeader("X-Household-Id") String householdId,
                       @RequestHeader("X-Household-Role") String role) {
        service.delete(householdId, role);
    }

    /**
     * Elks lid: de model-lijst van <b>de</b> provider van dit huishouden
     * (de opgeslagen key wordt intern gebruikt, API.md §8). Niet-geconfigureerd
     * → {@code 400 LLM_CONFIG_MISSING}; provider-fout →
     * {@code 502 LLM_UPSTREAM_ERROR} met Nederlandse melding.
     */
    @GetMapping("/models")
    public List<ModelDto> models(@RequestHeader("X-User-Id") String userId,
                                 @RequestHeader("X-Household-Id") String householdId) {
        return service.models(householdId);
    }
}
