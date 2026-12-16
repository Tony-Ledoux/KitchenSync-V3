package be.kitchensync.recipe.repository;

import be.kitchensync.recipe.domain.Product;
import org.springframework.data.domain.Pageable;
import org.springframework.data.mongodb.core.MongoTemplate;
import org.springframework.data.mongodb.core.query.Criteria;
import org.springframework.data.mongodb.core.query.Query;

import java.util.Arrays;
import java.util.List;
import java.util.regex.Pattern;

/**
 * Mongo-implementatie van {@link ProductQuery} (Spring Data fragment —
 * wordt automatisch aan {@code ProductRepository} gekoppeld op naam).
 */
public class ProductQueryImpl implements ProductQuery {

    private final MongoTemplate mongo;

    public ProductQueryImpl(MongoTemplate mongo) {
        this.mongo = mongo;
    }

    @Override
    public List<Product> findVisible(String householdId, String scope, String category,
                                     String search, Pageable pageable) {
        return mongo.find(query(householdId, scope, category, search).with(pageable), Product.class);
    }

    @Override
    public long countVisible(String householdId, String scope, String category, String search) {
        return mongo.count(query(householdId, scope, category, search), Product.class);
    }

    private Query query(String householdId, String scope, String category, String search) {
        // Canoniek: Criteria.where(...) als eerste, daarna .and(...)-ketting.
        // {deletedAt: null} matcht zowel expliciet-null als ontbrekend veld.
        // NB: géén `householdId`-conditie in [base]-deel — die staat exact
        // één keer hieronder (twee condities op dezelfde key = ongeldige
        // Mongo-query).
        Criteria c = Criteria.where("deletedAt").is(null);
        if (category != null && !category.isBlank()) {
            c.and("category").is(category.trim());
        }
        if (search != null && !search.trim().isEmpty()) {
            c.and("name").regex(Pattern.quote(search.trim()), "i");
        }

        String hh = householdId == null || householdId.isBlank() ? null : householdId.trim();
        if ("global".equals(scope)) {
            c.and("householdId").is(null);
        } else if ("household".equals(scope)) {
            // Zonder huishouden = geen eigen producten
            // (never-match → leeg resultaat, géén fout).
            c.and("householdId").is(hh == null ? "" : hh);
        } else if (hh != null) {
            // Zonder scope: globaal + eigen huishouden; andermans blijft uit.
            c.and("householdId").in(Arrays.asList(null, hh));
        } else {
            c.and("householdId").is(null);
        }
        return new Query(c);
    }
}
