package be.kitchensync.planning.domain;

/**
 * Soort maaltijd (API.md §5, v0.1.33): hoofdgerecht óf dessert —
 * uniek per huishouden + dag + type.
 */
public enum MealType {
    MAIN, DESSERT
}
