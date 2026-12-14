package be.kitchensync.auth.repository;

import be.kitchensync.auth.domain.Membership;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface MembershipRepository extends JpaRepository<Membership, String> {

    List<Membership> findByUserIdOrderByAddedAtAsc(String userId);

    Optional<Membership> findByHouseholdIdAndUserId(String householdId, String userId);

    List<Membership> findByHouseholdId(String householdId);

    long countByHouseholdId(String householdId);

    void deleteByHouseholdIdAndUserId(String householdId, String userId);

    void deleteByHouseholdId(String householdId);

    /** Account-verwijdering (API.md v0.1.20): alle lidmaatschappen van deze user kwijt. */
    void deleteByUserId(String userId);
}
