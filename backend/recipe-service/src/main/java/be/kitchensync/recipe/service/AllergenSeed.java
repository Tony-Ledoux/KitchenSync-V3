package be.kitchensync.recipe.service;

import be.kitchensync.recipe.domain.Allergen;
import be.kitchensync.recipe.repository.AllergenRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.stereotype.Component;

/**
 * Seedt de allergen-masterlist bij opstarten (API.md §4: "ge-seed: EU-14").
 * Idempotent: alleen ontbrekende allergenen worden aangemaakt; bestaande
 * documenten (eventueel aangepaste naam/voorbeelden) blijven onaangetast.
 */
@Slf4j
@Component
@RequiredArgsConstructor
public class AllergenSeed implements ApplicationRunner {

    private final AllergenRepository repository;

    @Override
    public void run(ApplicationArguments args) {
        int created = 0;
        for (AllergenCatalog.Entry entry : AllergenCatalog.EU14) {
            if (repository.findById(entry.id()).isEmpty()) {
                repository.save(new Allergen(entry.id(), entry.name(), entry.examples(), entry.order()));
                created++;
            }
        }
        if (created > 0) {
            log.info("Allergen-masterlist: {} allergen(en) aangemaakt (totaal {})",
                    created, AllergenCatalog.EU14.size());
        }
    }
}
