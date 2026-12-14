package be.kitchensync.auth.repository;

import be.kitchensync.auth.domain.EmailChangeToken;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.Optional;

public interface EmailChangeTokenRepository extends JpaRepository<EmailChangeToken, String> {

    Optional<EmailChangeToken> findByTokenHash(String tokenHash);

    /** SHA-256 van de 6-cijferige code uit de verificatie-e-mail. */
    Optional<EmailChangeToken> findByCodeHash(String codeHash);

    /** SHA-256 van de gemitte confirm-token (na een geslaagde code-check). */
    Optional<EmailChangeToken> findByConfirmTokenHash(String confirmTokenHash);

    /** Nieuwste record van een user (integratietests lezen token/code vandaar). */
    Optional<EmailChangeToken> findFirstByUserIdOrderByCreatedAtDesc(String userId);

    /**
     * Een nieuw request vervangt het actieve record van deze user:
     * actieve (nog ongebruikte) records wissen, historische (used) laten staan.
     */
    void deleteAllByUserIdAndUsedAtIsNull(String userId);

    /** Account-verwijdering (API.md v0.1.20): ook de (historische) wijzigings-records van een gewist account. */
    void deleteAllByUserId(String userId);
}
