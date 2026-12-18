package be.kitchensync.planning;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.scheduling.annotation.EnableScheduling;

/**
 * {@code @EnableScheduling}: de 25 s-{@code pong} keep-alive van de
 * boodschappen-SSE-streams (API.md §11, v0.1.34) draait op
 * {@code @Scheduled}.
 */
@SpringBootApplication
@EnableScheduling
public class PlanningServiceApplication {

    public static void main(String[] args) {
        SpringApplication.run(PlanningServiceApplication.class, args);
    }
}
