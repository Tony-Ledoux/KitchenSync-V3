package be.kitchensync.ai.repository;

import be.kitchensync.ai.domain.AiSettings;
import org.springframework.data.jpa.repository.JpaRepository;

/**
 * LLM-instellingen per huishouden (API.md §8). Alle queries zijn
 * huishoudens-gerelateerd (tenancy): {@code householdId} is de PK —
 * buiten-jouw-tenant = rij bestaat niet = {@code 400 LLM_CONFIG_MISSING}
 * via de service-laag.
 */
public interface AiSettingsRepository extends JpaRepository<AiSettings, String> {

    /** Cascade-delete (auth-service) én "instellingen wissen". */
    void deleteByHouseholdId(String householdId);
}
