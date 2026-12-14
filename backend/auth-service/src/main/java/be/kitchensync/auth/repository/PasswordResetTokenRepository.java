package be.kitchensync.auth.repository;

import be.kitchensync.auth.domain.PasswordResetToken;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.Optional;

public interface PasswordResetTokenRepository extends JpaRepository<PasswordResetToken, String> {

    Optional<PasswordResetToken> findByTokenHash(String tokenHash);

    /** SHA-256 van de 6-cijferige code uit de reset-e-mail (v0.1.8). */
    Optional<PasswordResetToken> findByCodeHash(String codeHash);

    /** SHA-256 van de gemitte confirm-token (v0.1.8, na een geslaagde code-check). */
    Optional<PasswordResetToken> findByConfirmTokenHash(String confirmTokenHash);

    /**
     * Een nieuw request vervangt het actieve record van deze user:
     * actieve (nog ongebruikte) records wissen, historische (used) laten staan.
     */
    void deleteAllByUserIdAndUsedAtIsNull(String userId);

    /** Account-verwijdering (API.md v0.1.20): ook de (historische) reset-records van een gewist account. */
    void deleteAllByUserId(String userId);
}
