package be.kitchensync.file.config;

import io.minio.BucketExistsArgs;
import io.minio.MakeBucketArgs;
import io.minio.MinioClient;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/**
 * MinioClient (S3-compatibel → RustFS) + bucket-creatie bij opstart.
 * Credentials uit [FileProperties] (env-vars met dev-defaults).
 */
@Configuration
@EnableConfigurationProperties(FileProperties.class)
public class S3Config {

    private static final Logger log = LoggerFactory.getLogger(S3Config.class);

    @Bean
    public MinioClient minioClient(FileProperties props) {
        MinioClient client = MinioClient.builder()
                .endpoint(props.s3().endpoint())
                .region(props.s3().region())
                .credentials(props.s3().accessKey(), props.s3().secretKey())
                .build();
        ensureBucket(client, props.s3().bucket());
        return client;
    }

    private void ensureBucket(MinioClient client, String bucket) {
        try {
            boolean exists = client.bucketExists(BucketExistsArgs.builder().bucket(bucket).build());
            if (!exists) {
                client.makeBucket(MakeBucketArgs.builder().bucket(bucket).build());
                log.info("Bucket {} aangemaakt", bucket);
            }
        } catch (Exception e) {
            // Een unreachable S3 moet de app niet crashen bij opstart
            // (healthcheck + de requests zelf melden de fout); maar wel
            // zichtbaar in de logs.
            log.error("Bucket {} kon niet gecontroleerd/aangemaakt worden: {}", bucket, e.getMessage());
        }
    }
}
