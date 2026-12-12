package be.kitchensync.auth.repository;

import be.kitchensync.auth.domain.RefreshSession;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

import java.util.Optional;

public interface RefreshSessionRepository extends JpaRepository<RefreshSession, String> {

    Optional<RefreshSession> findByTokenHash(String tokenHash);

    /**
     * Reuse-detectie: alle actieve + gerodeerde sessies van deze user in dit
     * huishouden. {@code REQUIRES_NEW} zodat de invalidering commit in zijn eigen
     * transactie — de aanroeper gooit daarna een exception die een omvattende
     * transactie zou laten terugdraaien (waarna de sessies alsnog levend zijn).
     */
    @Modifying
    @Transactional(propagation = Propagation.REQUIRES_NEW)
    @Query("delete from RefreshSession s where s.userId = :userId and s.householdId = :householdId")
    void deleteByUserIdAndHouseholdId(String userId, String householdId);

    /** Setup-sessies (householdId IS NULL) van deze user — logout en reuse-detectie. */
    @Modifying
    @Transactional(propagation = Propagation.REQUIRES_NEW)
    @Query("delete from RefreshSession s where s.userId = :userId and s.householdId is null")
    void deleteSetupSessionsByUserId(String userId);

    /** Huishouden cascade-verwijderen: alle sessies van alle leden kwijt. */
    @Modifying
    @Query("delete from RefreshSession s where s.householdId = :householdId")
    void deleteByHouseholdId(@Param("householdId") String householdId);

    /**
     * Wachtwoord-reset (API.md v0.1.4): **alle** sessies van deze user —
     * elk huishouden + de setup-sessie. {@code REQUIRES_NEW} zoals de
     * reuse-detectie: de invalidering commit onafhankelijk van de
     * omvattende transactie van de aanroeper.
     */
    @Modifying
    @Transactional(propagation = Propagation.REQUIRES_NEW)
    @Query("delete from RefreshSession s where s.userId = :userId")
    void deleteAllByUserId(@Param("userId") String userId);
}
