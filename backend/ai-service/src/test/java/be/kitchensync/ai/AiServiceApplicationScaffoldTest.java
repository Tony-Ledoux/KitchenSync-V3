package be.kitchensync.ai;

import org.junit.jupiter.api.Test;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Scaffold smoke test: proves the module compiles and the test stack runs.
 * Replaced by real unit + integration tests (Testcontainers) in step 2.
 */
class AiServiceApplicationScaffoldTest {

    @Test
    void scaffoldCompiles() {
        assertThat(AiServiceApplication.class).isNotNull();
    }
}
