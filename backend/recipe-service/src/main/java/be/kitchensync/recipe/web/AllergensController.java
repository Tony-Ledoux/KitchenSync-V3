package be.kitchensync.recipe.web;

import be.kitchensync.recipe.service.AllergenService;
import be.kitchensync.recipe.web.dto.AllergenDto;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

/**
 * recipe-service (API.md §4).
 *
 * <p>Tenant-context komt <b>alleen</b> uit de gateway-headers
 * ({@code X-User-Id}/...), nooit uit de request-body (AGENTS.md).
 */
@RestController
@RequestMapping("/recipes")
public class AllergensController {

    private final AllergenService service;

    public AllergensController(AllergenService service) {
        this.service = service;
    }

    /**
     * Allergen-masterlist voor UI-dropdowns (API.md §4). Vereist een geldige
     * sessie ({@code (auth)}): zonder {@code X-User-Id} → 401 UNAUTHENTICATED.
     */
    @GetMapping("/allergens")
    public List<AllergenDto> allergens(@RequestHeader("X-User-Id") String userId) {
        return service.list();
    }
}
