package be.kitchensync.ai.web;

import java.util.concurrent.CompletableFuture;

/**
 * Signaal dat de client een request heeft geannuleerd.
 *
 * <p>Wanneer de app "Annuleer" drukt stuurt ze een
 * {@code POST /ai/generate-recipe/cancel} (met de zelfde
 * {@code X-Request-Id} als bij de aanvraag); de controller activeert dan dit
 * signaal via {@link #abort()}. De LLM-client hangt een handler erop
 * ({@link #onAborted(Runnable)}) die de in-vlucht-provider-call annuleert:
 * de socket naar de provider sluit en de provider stopt — er worden dus
 * geen credits meer verbrand nadat de gebruiker opgegeven heeft.
 *
 * <p>Once-and-forever: eenmaal geannuleerd blijft het signaal geannuleerd,
 * en een latere {@link #onAborted(Runnable)}-handler draait direct uit.
 */
public final class RequestCancellation {

    private final CompletableFuture<Void> aborted = new CompletableFuture<>();

    /** Markeert de request als geannuleerd (idempotent). */
    public void abort() {
        aborted.complete(null);
    }

    public boolean isAborted() {
        return aborted.isDone();
    }

    /**
     * Registreert een actie voor het annuleringsmoment. Is het signaal al
     * geannuleerd, draait {@code action} direct uit op de aanroepende thread.
     */
    public void onAborted(Runnable action) {
        aborted.thenRun(action);
    }
}
