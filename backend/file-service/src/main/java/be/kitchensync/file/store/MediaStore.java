package be.kitchensync.file.store;

import java.io.InputStream;

/**
 * Opslag-abstractie voor mediabestanden (API.md §7). De controller hangt
 * af van deze interface, niet van minio — tests gebruiken een in-memory
 * [InMemoryMediaStore] en de productie gebruikt [S3MediaStore] (RustFS).
 *
 * <p>Paden zijn de object-keys uit {@code FilePaths}:
 * {@code {householdId}/{scope}/…} of {@code public/catalog/…}.
 */
public interface MediaStore {

    /**
     * Slaat [bytes] op op [key] met [contentType] ({@code image/jpeg} of
     * {@code image/png}).
     */
    void put(String key, byte[] bytes, String contentType);

    /**
     * Haalt het bestand op op [key]; {@code Optional.empty()} als het
     * niet bestaat. Gooit [StorageException] bij een opslagfout
     * (bv. S3 onbereikbaar).
     */
    java.util.Optional<StoredObject> get(String key);

    /**
     * Verwijdert het bestand op [key]; {@code false} als het niet
     * bestond (→ de controller antwoordt 404).
     */
    boolean delete(String key);

    /** Een opgeslagen bestand: byte-gegevens + content-type + grootte. */
    record StoredObject(byte[] bytes, String contentType, long size) {
        public InputStream stream() {
            return new java.io.ByteArrayInputStream(bytes);
        }
    }

    /** Opslagfout → 500 INTERNAL (geen stacktrace naar de client). */
    class StorageException extends RuntimeException {
        public StorageException(String message, Throwable cause) {
            super(message, cause);
        }
    }
}
