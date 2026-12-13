package be.kitchensync.recipe.web;

import be.kitchensync.recipe.service.ProductService;
import be.kitchensync.recipe.web.dto.CreateProductRequest;
import be.kitchensync.recipe.web.dto.PageResponse;
import be.kitchensync.recipe.web.dto.ProductDto;
import be.kitchensync.recipe.web.dto.UpdateProductRequest;
import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/**
 * Productcatalogus (API.md §4).
 *
 * <p>Tenant-context komt <b>alleen</b> uit de gateway-headers
 * ({@code X-User-Id}/{@code X-Household-Id}) — nooit uit de body (AGENTS.md).
 * Buiten-jouw-huishouden = {@code 404} (anti-lek).
 */
@RestController
@RequestMapping("/recipes/products")
public class ProductsController {

    private final ProductService service;

    public ProductsController(ProductService service) {
        this.service = service;
    }

    /**
     * Globale + eigen huishoud-producten (actief), gefilterd op
     * {@code category} en case-insensitieve {@code search} op de naam.
     *
     * <p>{@code scope} (API.md §4, v0.1.16): {@code global} = alleen globale
     * producten, {@code household} = alleen eigen huishoud-producten — de
     * paginatie-tellers zijn dan per scope correct (i.p.v. client-side
     * filteren op {@code global}). Zonder {@code scope} = beide samen
     * (huidig gedrag, ongewijzigd).
     */
    @GetMapping
    public PageResponse<ProductDto> list(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader(value = "X-Household-Id", required = false) String householdId,
            @RequestParam(defaultValue = "") String search,
            @RequestParam(required = false) String category,
            @RequestParam(required = false) String scope,
            @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "20") int size) {
        return service.list(householdId, category, search, scope, page, Math.min(size, 100));
    }

    /** Nieuw huishoud-eigen product. */
    @PostMapping
    public ProductDto create(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @Valid @RequestBody CreateProductRequest request) {
        return service.create(householdId, request);
    }

    /** Globaal of eigen product; andermans/niet-bestaand → 404. */
    @GetMapping("/{id}")
    public ProductDto get(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader(value = "X-Household-Id", required = false) String householdId,
            @PathVariable String id) {
        return service.get(id, householdId);
    }

    /** Alleen huishoud-eigen; globaal → 404. */
    @PatchMapping("/{id}")
    public ProductDto update(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @PathVariable String id,
            @Valid @RequestBody UpdateProductRequest request) {
        return service.update(id, householdId, request);
    }

    /** Alleen huishoud-eigen (soft-delete); globaal → 404. */
    @DeleteMapping("/{id}")
    public ResponseEntity<Void> delete(
            @RequestHeader("X-User-Id") String userId,
            @RequestHeader("X-Household-Id") String householdId,
            @PathVariable String id) {
        service.delete(id, householdId);
        return ResponseEntity.noContent().build();
    }
}
