package be.kitchensync.auth.service;

import be.kitchensync.auth.domain.ChildProfile;
import be.kitchensync.auth.repository.ChildProfileRepository;
import be.kitchensync.auth.web.ApiException;
import be.kitchensync.auth.web.dto.ChildDto;
import be.kitchensync.auth.web.dto.CreateChildRequest;
import be.kitchensync.auth.web.dto.PatchChildRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.UUID;

/**
 * Kindprofielen (API.md §3 "Kindprofielen"): per huishouden, géén account,
 * beheerd door alle leden (elke lid mag aanpassen/verwijderen).
 */
@Service
public class ChildProfileService {

    private final ChildProfileRepository children;
    private final TenancyGuard tenancy;

    public ChildProfileService(ChildProfileRepository children, TenancyGuard tenancy) {
        this.children = children;
        this.tenancy = tenancy;
    }

    @Transactional(readOnly = true)
    public List<ChildDto> list(String householdId, String callerId) {
        tenancy.requireMember(householdId, callerId);
        return children.findByHouseholdIdOrderByCreatedAtAsc(householdId).stream()
                .map(this::toDto).toList();
    }

    @Transactional
    public ChildDto create(String householdId, String callerId, CreateChildRequest req) {
        tenancy.requireMember(householdId, callerId);
        ChildProfile child = new ChildProfile(
                UUID.randomUUID().toString(),
                householdId,
                req.name().trim(),
                req.birthDate(),
                toRefs(req.allergens()),
                toRefs(req.avoidProducts()));
        children.save(child);
        return toDto(child);
    }

    /** Alleen meegestuurde velden worden bijgewerkt. */
    @Transactional
    public ChildDto patch(String householdId, String callerId, String childId, PatchChildRequest req) {
        tenancy.requireMember(householdId, callerId);
        ChildProfile child = children.findById(childId)
                .filter(c -> c.getHouseholdId().equals(householdId))
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Dit kindprofiel hoort niet bij dit huishouden."));

        if (req.name() != null && !req.name().isBlank()) {
            child.setName(req.name().trim());
        }
        if (req.birthDate() != null) {
            child.setBirthDate(req.birthDate());
        }
        if (req.allergens() != null) {
            child.setAllergens(toRefs(req.allergens()));
        }
        if (req.avoidProducts() != null) {
            child.setAvoidProducts(toRefs(req.avoidProducts()));
        }
        if (req.scheduleRef() != null) {
            child.setScheduleRef(req.scheduleRef());
        }
        children.save(child);
        return toDto(child);
    }

    @Transactional
    public void delete(String householdId, String callerId, String childId) {
        tenancy.requireMember(householdId, callerId);
        ChildProfile child = children.findById(childId)
                .filter(c -> c.getHouseholdId().equals(householdId))
                .orElseThrow(() -> new ApiException(404, "RESOURCE_NOT_FOUND",
                        "Dit kindprofiel hoort niet bij dit huishouden."));
        children.delete(child);
    }

    // ── Mapping ────────────────────────────────────────────────────────

    private List<String> toRefs(List<String> ids) {
        return AuthService.normalizeIdList(ids);
    }

    private ChildDto toDto(ChildProfile child) {
        return new ChildDto(
                child.getId(),
                child.getName(),
                child.getBirthDate(),
                // Lazy-collectie binnen de transactie kopiëren (anders
                // LazyInitializationException bij de JSON-serialisatie);
                // normalizeIdList: oude NULL-`allergen_id`-rijen (vóór
                // v0.1.14) lekken géén null de API in.
                List.copyOf(AuthService.normalizeIdList(child.getAllergens())),
                List.copyOf(AuthService.normalizeIdList(child.getAvoidProducts())),
                child.getScheduleRef());
    }
}
