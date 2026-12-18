package be.kitchensync.planning.web.dto;

import java.util.List;

/**
 * {@code GET /planning/shoppinglist} (API.md §5, v0.1.34):
 * {@code {items: [...]}} — de volledige lijst (ook de re-sync-bron
 * bij SSE-streamherstel, §11).
 */
public record ShoppingListResponse(
        List<ShoppingListItemDto> items
) {
}
