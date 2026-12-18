package be.kitchensync.planning.sse;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.web.servlet.mvc.method.annotation.SseEmitter;

import java.io.IOException;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArraySet;

/**
 * SSE-emitter-registry per huishouden (API.md §11, v0.1.34).
 *
 * <p>Elk huishouden heeft nul of meer openstaande
 * {@code /planning/shoppinglist/events}-streams. Elke boodschappenmutatie
 * wordt naar <b>alle</b> streams van <b>dat</b> huishouden gecompleteerd
 * (tenant-isolatie: een ander huishouden hoort er nooit iets van).
 *
 * <p>Deadline: {@code SseEmitter(0)} = géén timeout — de stream blijft
 * open totdat de client sluit, de server het emittiert of de socket
 * valt. De 25 s-{@code pong} houdt de stream actief voor tussentijdse
 * infra (gateway/Netty) zodat die hem niet als inactief afsluiten.
 */
@Component
public class ShoppingListEvents {

    private static final Logger log = LoggerFactory.getLogger(ShoppingListEvents.class);

    private final Map<String, Set<SseEmitter>> emitters = new ConcurrentHashMap<>();

    /**
     * Nieuwe stream voor het huishouden. [userId] wordt meegegeven voor
     * de (eventuele) audit-log maar is niet in het event zelf.
     */
    public SseEmitter subscribe(String householdId) {
        SseEmitter emitter = new SseEmitter(0L); // 0 = géén timeout (SSE mag openblijven)
        emitters.computeIfAbsent(householdId, k -> new CopyOnWriteArraySet<>()).add(emitter);
        Runnable remove = () -> removeEmitter(householdId, emitter);
        emitter.onCompletion(remove);
        emitter.onTimeout(remove);
        emitter.onError(t -> remove.run());
        return emitter;
    }

    /**
     * Stuur een event naar alle openstaande streams van het huishouden.
     * Dode emitters (client weg, socket gesloten) worden stil verwijderd —
     * één kapotte stream mag géén impact hebben op de rest.
     */
    public void broadcast(String householdId, String event, Object data) {
        Set<SseEmitter> set = emitters.get(householdId);
        if (set == null || set.isEmpty()) {
            return;
        }
        for (SseEmitter emitter : set) {
            try {
                emitter.send(SseEmitter.event().name(event).data(data));
            } catch (IOException | IllegalStateException e) {
                removeEmitter(householdId, emitter);
            }
        }
    }

    /** Keep-alive: elke 25 s een {@code pong} naar álle openstaande streams. */
    @Scheduled(fixedDelay = 25_000L)
    public void keepAlive() {
        for (Map.Entry<String, Set<SseEmitter>> e : emitters.entrySet()) {
            broadcast(e.getKey(), "pong", Map.of());
        }
    }

    private void removeEmitter(String householdId, SseEmitter emitter) {
        Set<SseEmitter> set = emitters.get(householdId);
        if (set != null) {
            set.remove(emitter);
            if (set.isEmpty()) {
                emitters.remove(householdId, set);
            }
        }
        log.debug("SSE-verbinding gesloten voor huishouden {} (overgebleven: {})",
                householdId, set == null ? 0 : set.size());
    }

    /** Test-observable: aantal openstaande streams voor het huishouden. */
    public int activeCount(String householdId) {
        Set<SseEmitter> set = emitters.get(householdId);
        return set == null ? 0 : set.size();
    }
}
