package be.kitchensync.auth.repository;

import be.kitchensync.auth.domain.PasswordResetToken;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.Optional;

public interface PasswordResetTokenRepository extends JpaRepository<PasswordResetToken, String> {

    Optional<PasswordResetToken> findByTokenHash(String tokenHash);

    /**
     * Een nieuw request vervangt het actieve token van deze user:
     * actieve (nog ongebruikte) tokens wissen, historische (used) laten staan.
     */
    void deleteAllByUserIdAndUsedAtIsNull(String userId);
}
