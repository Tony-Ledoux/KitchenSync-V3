package be.kitchensync.file.config;

import org.springframework.boot.context.properties.ConfigurationProperties;

/**
 * Config uit {@code application.yml} (env-vars met dev-defaults,
 * AGENTS.md: echte secrets alleen via `.env`):
 *
 * <pre>
 * file:
 *   s3:
 *     endpoint / region / access-key / secret-key / bucket
 *   allowed-content-types: image/jpeg,image/png
 *   max-bytes: 8388608
 * </pre>
 */
@ConfigurationProperties(prefix = "file")
public record FileProperties(
        S3 s3,
        String allowedContentTypes,
        long maxBytes) {

    public record S3(
            String endpoint,
            String region,
            String accessKey,
            String secretKey,
            String bucket) {
    }
}
