package be.kitchensync.auth.repository;

import be.kitchensync.auth.domain.Invitation;
import be.kitchensync.auth.domain.InvitationStatus;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface InvitationRepository extends JpaRepository<Invitation, String> {

    Optional<Invitation> findByToken(String token);

    /** SHA-256-hash van de 6-cijferige code (v0.1.17) — zelfde binding als de reset-flow. */
    Optional<Invitation> findByCodeHash(String codeHash);

    List<Invitation> findByHouseholdIdAndStatusOrderByCreatedAtDesc(String householdId, InvitationStatus status);

    void deleteByHouseholdId(String householdId);
}
