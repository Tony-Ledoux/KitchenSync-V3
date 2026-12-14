package be.kitchensync.stock.domain;

/**
 * Opslaglocatietype — de waarden komen overeen met {@code StorageLocation.type}
 * in API.md §6: {@code IJSKAST | DIEPVRIEZER | KAST | ANDER}.
 *
 * <p>recipe-service gebruikt dezelfde enum als keys voor product-opslagregels
 * (API.md §4); beide services spreken dus over dezelfde locatietypes.
 */
public enum LocationType {
    IJSKAST,
    DIEPVRIEZER,
    KAST,
    ANDER
}
