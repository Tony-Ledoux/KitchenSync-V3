package be.kitchensync.ai.context;

import java.util.List;
import java.util.Map;

/**
 * Eén catalogus-product (API.md §4) zoals de ai-service hem nodig heeft
 * voor de prompt + de voorkeurs-opslag van een nieuw product.
 *
 * <p>{@code storage} is de (eventueel {@code null}) voorkeur- +
 * gesloten/open-duur per locatietype — de LLM gebruikt dit als leidraad
 * voor het opslagvoorstel van een nieuw product.
 */
public record ProductInfo(
        String id,
        String name,
        String unit,
        String categoryId,
        List<String> allergens,
        StorageInfo storage
) {

    /** Opslagregels (API.md §4 {@code Product.storage}). */
    public record StorageInfo(
            String preferred,          // KAST | IJSKAST | DIEPVRIEZER | ANDER
            Map<String, String> closed, // locatietype -> duur (ISO-8601 of "EXP")
            Map<String, String> open     // locatietype -> duur (ISO-8601), of null
    ) {
    }
}
