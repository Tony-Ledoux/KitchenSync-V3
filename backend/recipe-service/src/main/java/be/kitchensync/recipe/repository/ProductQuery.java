package be.kitchensync.recipe.repository;

import be.kitchensync.recipe.domain.Product;
import org.springframework.data.domain.Pageable;

import java.util.List;

/**
 * Gepaginieerde zichtbaarheid-query voor de productcatalogus (API.md §4).
 * Spring Data custom fragment (implementatie: {@link ProductQueryImpl}):
 * de Mongo-querytaal (Criteria/Query) blijft hiermee in de repository-laag,
 * {@code ProductService} zit op deze abstractie (DIP).
 *
 * <p>Regels:
 * <ul>
 *   <li>altijd {@code deletedAt = null} (actief, niet soft-gedelete);</li>
 *   <li>{@code scope=global} → alleen globale producten ({@code householdId: null});</li>
 *   <li>{@code scope=household} → alleen eigen producten (zonder huishouden:
 *       never-match → leeg resultaat, géén fout);</li>
 *   <li>s anders → globaal + eigen huishouden; andermans blijft uit.</li>
 * </ul>
 */
public interface ProductQuery {

    List<Product> findVisible(String householdId, String scope, String category,
                              String search, Pageable pageable);

    long countVisible(String householdId, String scope, String category, String search);
}
