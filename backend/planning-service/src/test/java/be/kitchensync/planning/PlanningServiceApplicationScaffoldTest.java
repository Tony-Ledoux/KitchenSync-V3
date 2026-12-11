package be.kitchensync.planning;

import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Scaffold smoke test: proves the module compiles and the test stack runs.
 * Replaced by real unit + integration tests (Testcontainers) in step 2.
 */
class PlanningServiceApplicationScaffoldTest {

    @Test
    void scaffoldCompiles() {
        assertThat(PlanningServiceApplication.class).isNotNull();
    }
}
