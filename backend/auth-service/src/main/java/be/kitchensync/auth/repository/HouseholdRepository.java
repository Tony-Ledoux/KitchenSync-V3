package be.kitchensync.auth.repository;

import be.kitchensync.auth.domain.Household;
import org.springframework.data.jpa.repository.JpaRepository;

public interface HouseholdRepository extends JpaRepository<Household, String> {
}
