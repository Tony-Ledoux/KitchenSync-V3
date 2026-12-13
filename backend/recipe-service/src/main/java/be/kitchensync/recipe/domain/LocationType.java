package be.kitchensync.recipe.domain;

/**
 * Opslaglocatietype — de waarden komen overeen met {@code StorageLocation.type}
 * in API.md §6 (stock-service): {@code IJSKAST | DIEPVRIEZER | KAST | ANDER}.
 *
 * <p>Product-storage-regels (API.md §4) gebruiken dezelfde enum als keys,
 * zodat recipe- en stock-service over dezelfde locatietypes spreken.
 *
 * <p>De <b>seed</b> gebruikt alleen {@code KAST}, {@code IJSKAST} en
 * {@code DIEPVRIEZER} als actieve storage-keys; {@code ANDER} is het
 * stock-side "custom locatie" type (huishouden-gedefinieerd) en komt
 * géén product-regel in — het hoort bij de runtime (voorraad), niet bij de
 * master data.
 */
public enum LocationType {
    KAST,
    IJSKAST,
    DIEPVRIEZER,
    ANDER
}
