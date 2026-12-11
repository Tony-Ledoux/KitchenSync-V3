package be.kitchensync.auth.repository;

import be.kitchensync.auth.domain.ChildProfile;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;

public interface ChildProfileRepository extends JpaRepository<ChildProfile, String> {

    List<ChildProfile> findByHouseholdIdOrderByCreatedAtAsc(String householdId);

    void deleteByHouseholdId(String householdId);
}
