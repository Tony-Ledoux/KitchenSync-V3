package be.kitchensync.auth.config;

import be.kitchensync.auth.jwt.JwtService;
import be.kitchensync.auth.repository.RefreshSessionRepository;
import be.kitchensync.auth.service.RefreshSessionService;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration
@EnableConfigurationProperties({AuthJwtProperties.class, InvitationProperties.class,
        PasswordResetProperties.class, EmailChangeProperties.class,
        CascadeProperties.class, MailProperties.class})
public class AuthConfig {

    @Bean
    public JwtService jwtService(AuthJwtProperties props) {
        return new JwtService(
                props.issuer(),
                props.accessTokenTtl(),
                props.refreshTokenTtl(),
                props.privateKey(),
                props.privateKeyFile());
    }

    @Bean
    public RefreshSessionService refreshSessionService(RefreshSessionRepository sessions,
                                                       AuthJwtProperties props) {
        return new RefreshSessionService(sessions, props.refreshTokenTtl().toSeconds());
    }
}
