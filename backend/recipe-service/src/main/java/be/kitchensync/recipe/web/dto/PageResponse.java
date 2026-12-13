package be.kitchensync.recipe.web.dto;

import java.util.List;

/**
 * Gecapitaaliseerde paginatie-retour (API.md §1):
 * {@code {content, totalElements, totalPages, page, size}}.
 */
public record PageResponse<T>(
        List<T> content,
        long totalElements,
        int totalPages,
        int page,
        int size
) {
    public static <T> PageResponse<T> of(List<T> content, long totalElements,
                                          int totalPages, int page, int size) {
        return new PageResponse<>(content, totalElements, totalPages, page, size);
    }
}
