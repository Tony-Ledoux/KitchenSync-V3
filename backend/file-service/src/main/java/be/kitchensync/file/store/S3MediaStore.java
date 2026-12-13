package be.kitchensync.file.store;

import be.kitchensync.file.config.FileProperties;
import io.minio.GetObjectArgs;
import io.minio.MinioClient;
import io.minio.PutObjectArgs;
import io.minio.RemoveObjectArgs;
import io.minio.StatObjectArgs;
import io.minio.StatObjectResponse;
import io.minio.errors.ErrorResponseException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;

/**
 * [MediaStore] op RustFS (S3-compatibel) via de minio-client.
 *
 * <p>Vertaalt S3-fouten: {@code NoSuchKey}/{@code NoSuchBucket} =
 * "niet gevonden" (→ {@code Optional.empty()}); alles anders =
 * [StorageException] (→ 500 INTERNAL).
 */
@Component
public class S3MediaStore implements MediaStore {

    private static final Logger log = LoggerFactory.getLogger(S3MediaStore.class);

    private final MinioClient client;
    private final String bucket;

    public S3MediaStore(MinioClient client, FileProperties props) {
        this.client = client;
        this.bucket = props.s3().bucket();
    }

    @Override
    public void put(String key, byte[] bytes, String contentType) {
        try {
            client.putObject(PutObjectArgs.builder()
                    .bucket(bucket)
                    .object(key)
                    .stream(new ByteArrayInputStream(bytes), bytes.length, -1)
                    .contentType(contentType)
                    .build());
        } catch (Exception e) {
            log.error("putObject {} mislukt", key, e);
            throw new StorageException("De mediaopslag is niet bereikbaar.", e);
        }
    }

    @Override
    public java.util.Optional<StoredObject> get(String key) {
        StatObjectResponse stat = statOrNull(key);
        if (stat == null) {
            return java.util.Optional.empty();
        }
        try {
            // minio 8.5.x: getObject retourneert een InputStream-subtype.
            try (InputStream in = client.getObject(GetObjectArgs.builder()
                    .bucket(bucket)
                    .object(key)
                    .build())) {
                byte[] bytes = in.readAllBytes();
                String contentType = stat.contentType() == null
                        ? "application/octet-stream" : stat.contentType();
                return java.util.Optional.of(new StoredObject(bytes, contentType, bytes.length));
            }
        } catch (Exception e) {
            log.error("getObject {} mislukt", key, e);
            throw new StorageException("Het bestand kon niet worden opgehaald.", e);
        }
    }

    @Override
    public boolean delete(String key) {
        if (statOrNull(key) == null) {
            return false;
        }
        try {
            client.removeObject(RemoveObjectArgs.builder()
                    .bucket(bucket)
                    .object(key)
                    .build());
            return true;
        } catch (Exception e) {
            log.error("removeObject {} mislukt", key, e);
            throw new StorageException("Het bestand kon niet worden verwijderd.", e);
        }
    }

    /** StatObjectResponse of {@code null} (niet gevonden); anders StorageException. */
    private StatObjectResponse statOrNull(String key) {
        try {
            return client.statObject(StatObjectArgs.builder()
                    .bucket(bucket)
                    .object(key)
                    .build());
        } catch (ErrorResponseException e) {
            String code = e.errorResponse() != null ? e.errorResponse().code() : null;
            if ("NoSuchKey".equals(code) || "NoSuchBucket".equals(code)) {
                return null;
            }
            throw new StorageException("De mediaopslag gaf een onverwachte fout.", e);
        } catch (Exception e) {
            throw new StorageException("De mediaopslag is niet bereikbaar.", e);
        }
    }

    private static byte[] readAll(InputStream in) throws java.io.IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buf = new byte[8192];
        int n;
        while ((n = in.read(buf)) != -1) {
            out.write(buf, 0, n);
        }
        return out.toByteArray();
    }
}
