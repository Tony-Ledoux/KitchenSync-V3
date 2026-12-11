package be.kitchensync.gateway.config;

import be.kitchensync.gateway.jwt.JwtVerifier;
import be.kitchensync.gateway.service.FixedWindowRateLimiter;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/**
 * Auth-flow beans van de gateway (API.md §2.2/§9):
 *
 * <ul>
 *   <li>{@link JwtVerifier} — RS256-verificatie met de publieke key
 *       (de private leeft uitsluitend in auth-service);</li>
 *   <li>{@link FixedWindowRateLimiter} — in-memory fixed window,
 *       instelbaar via env ({@code RATE_LIMIT_RPM}, {@code RATE_LIMIT_WINDOW});</li>
 *   <li>{@code RefreshClient} — interne refresh-call (zelf {@code @Component}).</li>
 * </ul>
 */
@Configuration
@EnableConfigurationProperties({GatewayJwtProperties.class, RateLimitProperties.class, RefreshProperties.class})
public class GatewayAuthConfig {

    @Bean
    public JwtVerifier jwtVerifier(GatewayJwtProperties props) {
        return new JwtVerifier(props.issuer(), props.publicKey(), props.publicKeyFile());
    }

    @Bean
    public FixedWindowRateLimiter fixedWindowRateLimiter(RateLimitProperties props) {
        return new FixedWindowRateLimiter(props.requestsPerWindow(), props.window());
    }
}
