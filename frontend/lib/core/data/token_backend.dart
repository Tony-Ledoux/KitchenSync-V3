import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Afstratie over de veilige key-value-opslag voor tokens, zodat tests een
/// in-memory-backend kunnen injecteren in plaats van de echte
/// [FlutterSecureStorage] (OS-keychain/keyring) te raken.
///
/// [write] en [delete] zijn `Future<void>` (zoals de onderliggende
/// `flutter_secure_storage`); [read] levert `null` op als de key ontbreekt.
abstract class TokenBackend {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Productie-backend: de OS-gegarandeerde opslag van
/// `flutter_secure_storage` (Keychain op iOS, Keystore/EncryptedSharedPreferences
/// op Android, Keyring/Keychain op desktop).
class SecureTokenBackend implements TokenBackend {
  SecureTokenBackend() : _storage = FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Test-/dev-backend: lokaal in memory (geen persistentie).
class InMemoryTokenBackend implements TokenBackend {
  final Map<String, String> _data = {};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async {
    _data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _data.remove(key);
  }
}
