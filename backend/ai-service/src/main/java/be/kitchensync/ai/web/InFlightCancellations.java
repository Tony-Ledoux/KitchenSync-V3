package be.kitchensync.ai.web;

import org.springframework.stereotype.Component;

import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ConcurrentMap;

/**
 * Register van actieve (in-vlucht) AI-receptaanvragen die via
 * {@link RequestCancellation} geannuleerd kunnen worden zodra de client op
 * "Annuleer" drukt.
 *
 * <p>Waarom een register: een blocking servlet (Tomcat) kan een
 * client-afbraak bij een <i>trage</i> LLM-call niet betrouwbaar detecteren —
 * noch via de {@code DeferredResult}-callbacks (Spring 7 roept die niet aan),
 * noch via async-listeners (Tomcat firet die niet op een schoone close), en
 * ook niet via de request-inputstream (die geeft direct EOF na
 * body-consumptie). Het enige betrouwbare signaal is een failed write, maar
 * die corrumpeert het enkele JSON-antwoord. Daarom kiest de client expliciet:
 * op "Annuleer" stuurt ze een {@code POST /ai/generate-recipe/cancel} met de
 * zelfde {@code X-Request-Id} als bij de aanvraag, en deze register annuleert
 * dan de in-vlucht-provider-call (de socket naar de provider sluit — er
 * verbranden geen credits meer).
 *
 * <p>Tenancy (AGENTS.md): de {@code X-Request-Id} hoort bij exact één
 * huishouden; een cancel uit een ander huishouden vindt de call niet
 * (404, géén lekken van andermans requests).
 *
 * <p>Levensduur: een entry komt binnen bij {@link #register} en wordt
 * verwijderd zodra de request is afgerond (succes, fout of annulering) via
 * {@link #remove}. De LLM-call zelf heeft een harde timeout
 * ({@code ai.request-timeout}), dus een entry kan niet eeuwig blijven
 * hangen.
 */
@Component
public class InFlightCancellations {

    /** Een actieve request: het huishouden dat haar startte + het annuleringssignaal. */
    private record Entry(String householdId, RequestCancellation cancellation) {
    }

    private final ConcurrentMap<String, Entry> inFlight = new ConcurrentHashMap<>();

    /**
     * Registreert een actieve request. {@code requestId} is de correlatie-id
     * die de client koos (of een server-gegenereerde UUID);
     * {@code householdId} wordt bewaard voor de tenancy-check bij annulering.
     */
    public void register(String requestId, String householdId, RequestCancellation cancellation) {
        inFlight.put(requestId, new Entry(householdId, cancellation));
    }

    /**
     * Geeft het annuleringssignaal terug <b>als</b> de request nog actief is
     * én van dit huishouden — anders {@code null} (ongekend id óf andermans
     * request → de controller antwoordt met 404, conform AGENTS.md).
     */
    public RequestCancellation find(String requestId, String householdId) {
        Entry e = inFlight.get(requestId);
        if (e == null || !e.householdId().equals(householdId)) {
            return null;
        }
        return e.cancellation();
    }

    /** Verwijdert een request uit het register (afgerond of geannuleerd). */
    public void remove(String requestId) {
        inFlight.remove(requestId);
    }
}
