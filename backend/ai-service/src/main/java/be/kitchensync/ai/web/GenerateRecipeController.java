package be.kitchensync.ai.web;

import be.kitchensync.ai.service.RecipeGenerationService;
import be.kitchensync.ai.web.dto.GenerateRecipeRequest;
import be.kitchensync.ai.web.dto.RecipeProposal;
import jakarta.validation.Valid;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.context.request.async.DeferredResult;

import java.time.Duration;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.ExecutionException;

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
 * <p><b>Server-side annulering</b>: de response is een
 * {@link DeferredResult} — de LLM-call (tot {@code ai.request-timeout})
 * blokkeert géén request-thread. Een blocking servlet kan een client-afbraak
 * bij een trage call niet betrouwbaar detecteren (geen callback, geen
 * async-listener, geen inputstream-EOF — enkel een failed write die het
 * antwoord corrumpeert). Daarom kiest de client expliciet: de app stuurt bij
 * "Annuleer" een {@code POST /ai/generate-recipe/cancel} met de zelfde
 * {@code X-Request-Id} als bij de aanvraag. Die annuleert de in-vlucht-provider
 * call (de socket naar de provider sluit — de provider stopt, er verbranden
 * geen credits meer nadat de gebruiker opgegeven heeft). Zie
 * {@link InFlightCancellations}.
 *
 * <p>Fouten (API.md §1.1):
 * <ul>
 *   <li>{@code 400 LLM_CONFIG_MISSING} — geen AI-instelling voor dit huishouden;</li>
 *   <li>{@code 400 VALIDATION_ERROR} — ongeldige request-velden;</li>
 *   <li>{@code 502 CONTEXT_UNAVAILABLE} — zusterservices onbereikbaar;</li>
 *   <li>{@code 502 LLM_UPSTREAM_ERROR} — provider-fout / onbereikbaar /
 *       call duurde te lang;</li>
 *   <li>{@code 502 LLM_RESPONSE_INVALID} — antwoord onherkenbaar of bevat
 *       een te-voorkomend allergeen (geen automatische fix: veilig weigeren).</li>
 * </ul>
 */
@RestController
@RequestMapping("/ai")
public class GenerateRecipeController {

    private static final Logger log = LoggerFactory.getLogger(GenerateRecipeController.class);

    private final RecipeGenerationService service;
    private final InFlightCancellations inFlight;
    private final long asyncTimeoutMillis;

    public GenerateRecipeController(RecipeGenerationService service,
                                    InFlightCancellations inFlight,
                                    @Value("${ai.request-timeout:PT2M}") Duration requestTimeout) {
        this.service = service;
        this.inFlight = inFlight;
        // Margin bovenop de LLM-timeout: context-ophalen + serialisatie.
        // (zonder expliciete timeout zou de container-default — 30s — de
        // legitieme LLM-call van tot 2 min afkappen)
        this.asyncTimeoutMillis = requestTimeout.plusSeconds(30).toMillis();
    }

    /** Elks lid: genereer EEN recept-voorstel (niet bewaard). */
    @PostMapping("/generate-recipe")
    public DeferredResult<RecipeProposal> generate(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @RequestHeader(value = "X-Request-Id", required = false) String requestId,
            @Valid @RequestBody GenerateRecipeRequest req) {
        // Correlatie-id voor de annulering: de client mag de hare kiezen
        // (zodat ze bij "Annuleer" dezelfde kan meesturen), anders vullen we
        // er een server-side UUID aan.
        final String id = (requestId == null || requestId.isBlank())
                ? UUID.randomUUID().toString()
                : requestId;

        DeferredResult<RecipeProposal> result = new DeferredResult<>(asyncTimeoutMillis);
        RequestCancellation cancellation = new RequestCancellation();
        inFlight.register(id, householdId, cancellation);

        CompletableFuture<RecipeProposal> work =
                service.generate(userId, householdId, req, cancellation);
        work.whenComplete((proposal, error) -> {
            // De request is afgerond (succes, fout óf annulering): uit het
            // register halen zodat een late cancel een 404 geeft.
            inFlight.remove(id);
            if (cancellation.isAborted()) {
                // De client is vertrokken en heeft geannuleerd: de provider-call
                // is afgebroken en een response is onmogelijk — alleen loggen.
                log.debug("AI-receptaanvraag {} geannuleerd; géén response", id);
            } else if (error == null) {
                result.setResult(proposal);
            } else {
                // De CompletionException/ExecutionException-wrapper uit
                // whenComplete uitpakken zodat de ApiException (bv. 502, §1.1)
                // door de ApiExceptionHandler gematcht wordt — niet de
                // generieke 500.
                result.setErrorResult(unwrap(error));
            }
        });
        return result;
    }

    /**
     * {@code POST /ai/generate-recipe/cancel} — de app drukt "Annuleer".
     *
     * <p>Annuleert de in-vlucht-provider-call voor deze
     * {@code X-Request-Id} (de socket naar de provider sluit, de provider
     * stopt — géén credits meer). Retourneert {@code 204} als de request
     * gevonden en geannuleerd is; {@code 404 NOT_FOUND} als het id onbekend
     * is (reeds afgerond) of aan een ander huishouden hoort (tenancy,
     * AGENTS.md: buiten-jouw-tenant = 404).
     */
    @PostMapping("/generate-recipe/cancel")
    public ResponseEntity<Void> cancel(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @RequestHeader("X-Request-Id") String requestId) {
        RequestCancellation cancellation = inFlight.find(requestId, householdId);
        if (cancellation == null) {
            throw new ApiException(404, "NOT_FOUND",
                    "Deze AI-aanvraag is niet (meer) actief — er is niets te annuleren.");
        }
        cancellation.abort();
        // De request zelf ruimt zijn register-entry op zodra de (nu
        // afgebroken) LLM-call afloopt — we hoeven hier niet te verwijderen.
        return ResponseEntity.noContent().build();
    }

    /**
     * De {@link CompletionException}/{@link ExecutionException}-wrapper(en)
     * uit een {@code CompletableFuture}-uitkomst uitpakken tot de oorspronkelijke
     * oorzakelijke exceptie (bv. een {@link ApiException}), zodat de
     * {@code @ExceptionHandler} op het juiste type matcht.
     */
    private static Throwable unwrap(Throwable t) {
        while (t instanceof CompletionException || t instanceof ExecutionException) {
            Throwable cause = t.getCause();
            if (cause == null) {
                break;
            }
            t = cause;
        }
        return t;
    }
}
