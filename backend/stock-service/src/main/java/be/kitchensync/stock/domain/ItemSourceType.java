package be.kitchensync.stock.domain;

/**
 * Herkomst van een voorraaditem (API.md §6: {@code InventoryItem.source}).
 *
 * <p>Vandaag de dag alleen {@link #PREPARED_MEAL} (restjes): de app of
 * planning-service slaat dan het maaltijd-/receptreferentie mee op, zodat
 * het item later op herkomst kan worden getoond ("vandaag gekookt").
 */
public enum ItemSourceType {
    PREPARED_MEAL
}
