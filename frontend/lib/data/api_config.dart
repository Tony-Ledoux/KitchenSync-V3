import 'package:shared_preferences/shared_preferences.dart';

/// Eén centrale plek voor de server-URL (AGENTS.md: "server-URL uit één
/// centrale ApiConfig"). Alle API-calls bouwen hun URL uit [baseUrl].
///
/// De waarde is door de gebruiker instelbaar (instellingenscherm, ook vóór
/// aanmelden) en blijft lokaal bewaard via [SharedPreferencesAsync] (het
/// niet-legacy async-API van `shared_preferences`).
class ApiConfig {
  ApiConfig._();

  /// Gateway-default op de lokale dev-stack (zie `infra/docker-compose.yml`).
  static const String defaultBaseUrl = 'http://localhost:8080';

  static const String _prefsKey = 'gateway_base_url';

  /// Nieuw async-API: geen singleton, gewoon construeren. De actieve
  /// platformimplementatie komt uit `SharedPreferencesAsyncPlatform.instance`
  /// (Android/iOS op het device, in-memory store in de tests).
  static SharedPreferencesAsync get _prefs => SharedPreferencesAsync();

  static String _baseUrl = defaultBaseUrl;

  /// Huidige (ge-normaliseerde, zonder trailing slash) gateway-URL.
  static String get baseUrl => _baseUrl;

  /// Ladt de bewaarde URL bij app-start (valt terug op [defaultBaseUrl]).
  static Future<void> load() async {
    final stored = await _prefs.getString(_prefsKey);
    if (stored != null && isValidBaseUrl(stored)) {
      _baseUrl = _normalize(stored);
    }
  }

  /// `http(s)://host[:port]` — geen protocol, geen lege host.
  static bool isValidBaseUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return false;
    return (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty;
  }

  /// Bewaart de nieuwe URL. Geeft `null` terug bij succes, anders een
  /// Nederlandse foutmelding (app-toonbaar, conform het foutformat in API.md).
  static Future<String?> setBaseUrl(String url) async {
    final clean = _normalize(url);
    if (!isValidBaseUrl(clean)) {
      return 'Voer een geldige URL in, bijv. http://localhost:8080';
    }
    _baseUrl = clean;
    await _prefs.setString(_prefsKey, clean);
    return null;
  }

  /// Bouwt een absoluut URI voor [path] (bijv. `/actuator/health`).
  static Uri uriFor(String path) =>
      Uri.parse('$baseUrl${path.startsWith('/') ? path : '/$path'}');

  static String _normalize(String url) =>
      url.trim().replaceAll(RegExp(r'/+$'), '');

  /// Alleen voor tests: herstelt de default.
  static void resetForTests() => _baseUrl = defaultBaseUrl;
}
