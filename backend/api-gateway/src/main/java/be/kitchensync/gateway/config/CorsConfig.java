package be.kitchensync.gateway.config;

import be.kitchensync.gateway.filter.OrderedWebFilter;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.Ordered;
import org.springframework.web.cors.CorsConfiguration;
import org.springframework.web.cors.reactive.CorsWebFilter;
import org.springframework.web.cors.reactive.UrlBasedCorsConfigurationSource;
import org.springframework.web.server.WebFilter;

/**
 * Global CORS for local/browser testing (see docs/API.md §9).
 *
 * <p>Uses Spring's reactive {@link CorsWebFilter} — the servlet
 * {@code CorsFilter} is not usable on the WebFlux classpath (no servlet API).
 *
 * <p>Native mobile clients never send an {@code Origin} header and are
 * unaffected. Preflights are answered without touching the downstream services.
 *
 * <p>{@code allowCredentials} stays false: auth is header-based, no cookies.
 */
@Configuration
@EnableConfigurationProperties(CorsProperties.class)
public class CorsConfig {

    @Bean
    public WebFilter corsWebFilter(CorsProperties props) {
        CorsConfiguration config = new CorsConfiguration();
        config.setAllowedOrigins(props.allowedOrigins());
        config.setAllowedMethods(props.allowedMethods());
        config.setAllowedHeaders(props.allowedHeaders());
        config.setExposedHeaders(props.exposedHeaders());
        config.setMaxAge(props.maxAge());
        config.setAllowCredentials(false);

        UrlBasedCorsConfigurationSource source = new UrlBasedCorsConfigurationSource();
        source.registerCorsConfiguration("/**", config);
        // CORS moet het BUITENSTSTE webfilter zijn: preflights worden geantwoord
        // vóór de auth-check én 401/429-responses krijgen de CORS-headers mee.
        // (Een onge-ordreerd WebFilter krijgt door Spring het laagste prioriteit.)
        return new OrderedWebFilter(new CorsWebFilter(source), Ordered.HIGHEST_PRECEDENCE);
    }
}
