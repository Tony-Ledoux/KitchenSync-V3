/// Eenvoudige in-memory TTL-cache (per app-run; géén persistentie).
///
/// De TTL wordt bij elke [put] opgevraagd via [ttl] — zo heeft een
/// instellingwijziging (zie [CacheConfig], instellingspagina) direct
/// effect op nieuwe invoer, zonder de cache opnieuw aan te maken.
/// `Duration.zero` = cache uit (niets wordt bewaard, alles live).
///
/// Ontwerp: per-sessie, per isolate — de app deelt één [ApiClient] per
/// run, dus de caches zijn per sessie. Leegmaken gebeurt via
/// [CacheConfig.clearCaches] (logout / huishoudenswissel / TTL-wijziging)
/// of gerichte [invalidate] (een eigen CRUD op het gecachte object).
class TtlCache<V> {
  TtlCache({Duration Function()? ttl, DateTime Function()? clock})
      : _ttl = ttl ?? (() => const Duration(minutes: 3)),
        _clock = clock ?? DateTime.now;

  /// Levert de TTL op het moment van [put] (levende waarde, niet vast).
  final Duration Function() _ttl;

  /// Klok (injecteerbaar voor tests).
  final DateTime Function() _clock;

  final Map<String, _TtlEntry<V>> _entries = {};

  /// De waarde voor [key], of `null` (afwezig óf verlopen — verlopen
  /// invoer wordt direct verwijderd).
  V? get(String key) {
    final entry = _entries[key];
    if (entry == null) return null;
    if (entry.expiresAt.isBefore(_clock())) {
      _entries.remove(key);
      return null;
    }
    return entry.value;
  }

  /// Bewaart [value] onder [key] met de TTL die op dat moment geldt.
  void put(String key, V value) {
    final t = _ttl();
    if (t <= Duration.zero) {
      _entries.remove(key);
      return;
    }
    _entries[key] = _TtlEntry(value, _clock().add(t));
  }

  /// Verwijdert één invoer (gerichte invalidatie bij een eigen wijziging).
  void invalidate(String key) => _entries.remove(key);

  /// Leegt de hele cache (sessie-eind, TTL-wijziging, eigen CRUD).
  void clear() => _entries.clear();

  /// Aantal (niet-verlopen) invoeren — alleen voor tests/logging.
  int get length => _entries.length;
}

class _TtlEntry<V> {
  const _TtlEntry(this.value, this.expiresAt);

  final V value;
  final DateTime expiresAt;
}
