package be.kitchensync.file.store;

import java.util.Map;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;

/**
 * In-memory [MediaStore] voor de controller-tests — deterministisch,
 * géén S3/RustFS nodig.
 */
public class InMemoryMediaStore implements MediaStore {

    private final Map<String, StoredObject> objects = new ConcurrentHashMap<>();

    @Override
    public void put(String key, byte[] bytes, String contentType) {
        objects.put(key, new StoredObject(bytes.clone(), contentType, bytes.length));
    }

    @Override
    public Optional<StoredObject> get(String key) {
        return Optional.ofNullable(objects.get(key));
    }

    @Override
    public boolean delete(String key) {
        return objects.remove(key) != null;
    }

    /** Test-only: alle opgeslagen keys. */
    public java.util.Set<String> keys() {
        return objects.keySet();
    }
}
