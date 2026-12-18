package be.kitchensync.ai.web;

import be.kitchensync.ai.service.MenuSuggestionService;
import be.kitchensync.ai.web.dto.MenuProposal;
import be.kitchensync.ai.web.dto.SuggestMenuRequest;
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
 * AI-weekmenu (API.md §8, v0.1.33): {@code POST /ai/suggest-menu}.
 *
 * <p>Tenant-context komt uitsluitend uit de gateway-headers
 * ({@code X-User-Id}, {@code X-Household-Id}) — de body bevat géén
 * huishouden-id (AGENTS.md). Elks lid mag een voorstel laten maken
 * (lees-achtige actie, niets wordt bewaard).
 *
 * <p><b>Alleen een voorstel</b>: de service roept eerst de
 * <b>deterministische planning-motor</b> op (veilige, gescorede
 * kandidatenlijsten per dag) en laat de LLM alleen rangschikken onder die
 * veilige opties. De app toont het voorstel en pas na expliciete
 * goedkeuring {@code apply}-t ze het via
 * {@code POST /planning/week-menu/apply} (API.md §5).
 *
 * <p><b>Server-side annulering</b>: de response is een
 * {@link DeferredResult} — de LLM-call blokkeert géén request-thread. De app
 * stuurt bij "Annuleer" een {@code POST /ai/suggest-menu/cancel} met de
 * zelfde {@code X-Request-Id}; die breekt de in-vlucht-provider-call af
 * (géén credits meer). Zie {@link InFlightCancellations}.
 *
 * <p>Fouten (API.md §1.1):
 * <ul>
 *   <li>{@code 400 LLM_CONFIG_MISSING} — geen AI-instelling voor dit huishouden;</li>
 *   <li>{@code 502 CONTEXT_UNAVAILABLE} — de planning-service is onbereikbaar;</li>
 *   <li>{@code 502 LLM_UPSTREAM_ERROR} — provider-fout / onbereikbaar / call te lang;</li>
 *   <li>{@code 502 LLM_RESPONSE_INVALID} — antwoord onherkenbaar.</li>
 * </ul>
 */
@RestController
@RequestMapping("/ai")
public class SuggestMenuController {

    private static final Logger log = LoggerFactory.getLogger(SuggestMenuController.class);

    private final MenuSuggestionService service;
    private final InFlightCancellations inFlight;
    private final long asyncTimeoutMillis;

    public SuggestMenuController(MenuSuggestionService service,
                                 InFlightCancellations inFlight,
                                 @Value("${ai.request-timeout:PT2M}") Duration requestTimeout) {
        this.service = service;
        this.inFlight = inFlight;
        // Margin bovenop de LLM-timeout: planning-service + serialisatie.
        this.asyncTimeoutMillis = requestTimeout.plusSeconds(30).toMillis();
    }

    /** Elks lid: AI-weekmenu-voorstel voor de komende week (niet bewaard). */
    @PostMapping("/suggest-menu")
    public DeferredResult<MenuProposal> suggest(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @RequestHeader(value = "X-Request-Id", required = false) String requestId,
            @RequestBody(required = false) SuggestMenuRequest req) {
        // Correlatie-id voor de annulering: de client mag de hare kiezen
        // (zodat ze bij "Annuleer" dezelfde kan meesturen), anders vullen we
        // er een server-side UUID aan.
        final String id = (requestId == null || requestId.isBlank())
                ? UUID.randomUUID().toString()
                : requestId;

        DeferredResult<MenuProposal> result = new DeferredResult<>(asyncTimeoutMillis);
        RequestCancellation cancellation = new RequestCancellation();
        inFlight.register(id, householdId, cancellation);

        CompletableFuture<MenuProposal> work =
                service.suggest(userId, householdId, req, cancellation);
        work.whenComplete((proposal, error) -> {
            // De request is afgerond (succes, fout óf annulering): uit het
            // register halen zodat een late cancel een 404 geeft.
            inFlight.remove(id);
            if (cancellation.isAborted()) {
                log.debug("AI-weekmenu-aanvraag {} geannuleerd; géén response", id);
            } else if (error == null) {
                result.setResult(proposal);
            } else {
                // De CompletionException/ExecutionException-wrapper uit
                // whenComplete uitpakken zodat de ApiException (bv. 502, §1.1)
                // door de ApiExceptionHandler gematcht wordt — niet de 500.
                result.setErrorResult(unwrap(error));
            }
        });
        return result;
    }

    /**
     * {@code POST /ai/suggest-menu/cancel} — de app drukt "Annuleer".
     *
     * <p>Annuleert de in-vlucht-provider-call voor deze
     * {@code X-Request-Id} (de socket naar de provider sluit, de provider
     * stopt — géén credits meer). Retourneert {@code 204} als de request
     * gevonden en geannuleerd is; {@code 404 NOT_FOUND} als het id onbekend
     * is (reeds afgerond) of aan een ander huishouden hoort (tenancy,
     * AGENTS.md: buiten-jouw-tenant = 404).
     */
    @PostMapping("/suggest-menu/cancel")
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
     * uit een {@code CompletableFuture}-uitkomst uitpakken tot de
     * oorspronkelijke oorzakelijke exceptie (bv. een {@link ApiException}),
     * zodat de {@code @ExceptionHandler} op het juiste type matcht.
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
