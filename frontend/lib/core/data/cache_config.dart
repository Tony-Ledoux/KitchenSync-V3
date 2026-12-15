import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// De TTL van de lokale data-caches (product- en receptlijsten,
/// naam-lookups; zelfde patroon als [ApiConfig] / [AppTheme]).
///
/// **Waarom:** de gateway is rate-limited; de app haalde bij elke
/// tab-wissel en per ingrediënt opnieuw op. De caches zijn nu per TTL
/// (standaard 3 min) en worden leeggemaakt bij een eigen CRUD (zie de
/// services), bij logout/huishoudenswissel ([AuthService] roept
/// [clearCaches] via `SessionState`) en bij een TTL-wijziging.
///
/// **Instelbaar:** instellingen → "Algemeen" → "Gegevens-cache (TTL)".
/// `Duration.zero` = cache uit (altijd live). Lokaal bewaard via
/// [SharedPreferencesAsync] (niet-legacy async-API).
class CacheConfig {
  CacheConfig._();

  /// Standaard-TTL: 3 minuten.
  static const Duration defaultTtl = Duration(minutes: 3);

  /// Bovenlimiet voor de instelling (10 minuten).
  static const Duration maxTtl = Duration(minutes: 10);

  static const String _prefsKey = 'data_cache_ttl_seconds';

  /// Nieuw async-API: geen singleton, gewoon construeren. De actieve
  /// platformimplementatie komt uit `SharedPreferencesAsyncPlatform.instance`
  /// (Android/iOS op het device, in-memory store in de tests).
  static SharedPreferencesAsync get _prefs => SharedPreferencesAsync();

  /// Huidige TTL (`Duration.zero` = cache uit).
  static Duration _ttl = defaultTtl;

  static Duration get ttl => _ttl;

  /// Melder voor de instellingen-UI (zelfde patroon als
  /// [AppTheme.notifier]): de tile toont de geselecteerde waarde en
  /// herbouwt na een wijziging.
  static final ValueNotifier<Duration> _notifier = ValueNotifier(defaultTtl);

  static ValueListenable<Duration> get notifier => _notifier;

  /// Caches die leeggemaakt moeten worden. Services registreren zich via
  /// [registerCaches] (elke cache exact één keer — Dart initialiseren
  /// static fields één keer per isolate).
  static final List<void Function()> _clearers = [];

  /// Registreert een cache die bij [clearCaches] leeggemaakt wordt.
  static void registerCaches(void Function() clear) {
    if (!_clearers.contains(clear)) _clearers.add(clear);
  }

  /// Leegt alle geregistreerde caches. Wordt geropen bij:
  /// - logout / account verwijderen / sessie verloren (SessionState.clear);
  /// - huishoudenswissel (SessionState.apply met ander huishouden);
  /// - een TTL-wijziging in de instellingen (directe verversing).
  static void clearCaches() {
    for (final clear in List.of(_clearers)) {
      clear();
    }
  }

  /// Ladt de bewaarde TTL bij appstart (valt terug op [defaultTtl]).
  static Future<void> load() async {
    final stored = await _prefs.getInt(_prefsKey);
    if (stored == null) return;
    _set(Duration(seconds: stored));
  }

  /// Zet + bewaart de nieuwe TTL. Geeft `null` terug bij succes, anders
  /// een Nederlandse foutmelding (app-toonbaar). Een wijziging leegt
  /// daarna direct de caches (de nieuwe TTL moet direct gelden).
  static Future<String?> setTtl(Duration newTtl) async {
    if (newTtl.isNegative || newTtl > maxTtl) {
      return 'De TTL mag tussen 0 en 10 minuten liggen.';
    }
    _set(newTtl);
    await _prefs.setInt(_prefsKey, newTtl.inSeconds);
    clearCaches();
    return null;
  }

  static void _set(Duration newTtl) {
    _ttl = newTtl;
    _notifier.value = newTtl;
  }

  /// Alleen voor tests: wijzigt de TTL zonder persistentie (bv. om
  /// TTL-expiry of "cache uit" te simuleren).
  static void setTtlForTests(Duration newTtl) => _set(newTtl);

  /// Alleen voor tests: herstelt de default en leegt alle caches.
  /// (De registratie blijft gelden — de services zijn statisch en
  /// herinitiseren niet.)
  static void resetForTests() {
    clearCaches();
    _set(defaultTtl);
  }
}
