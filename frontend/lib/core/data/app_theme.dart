import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Eén centrale plek voor de thememodus (zelfde patroon als [ApiConfig]):
/// de instellingentoggle schrijft hier, `MyApp` leest [mode] uit en
/// bouwt opnieuw via [notifier].
///
/// De keuze blijft lokaal bewaard via [SharedPreferencesAsync] (het
/// niet-legacy async-API van `shared_preferences`).
class AppTheme {
  AppTheme._();

  static const String _prefsKey = 'theme_mode';

  /// Default: volg het systeem.
  static final ValueNotifier<ThemeMode> _mode = ValueNotifier(ThemeMode.system);

  /// Huidige thememodus.
  static ThemeMode get mode => _mode.value;

  /// Melder die `MyApp` subscribeert (ValueListenableBuilder) zodat een
  /// toggle in de instellingen direct het hele app-thema omschakelt.
  static ValueListenable<ThemeMode> get notifier => _mode;

  /// Ladt de bewaarde modus bij app-start (valt terug op [ThemeMode.system]).
  static Future<void> load() async {
    final stored = await _prefs.getString(_prefsKey);
    final parsed = _parse(stored);
    if (parsed != null) _mode.value = parsed;
  }

  /// Zet de nieuwe modus en bewaart ze (async, niet vergeten te `await`).
  static Future<void> setMode(ThemeMode mode) {
    _mode.value = mode;
    return _prefs.setString(_prefsKey, _serialize(mode));
  }

  static SharedPreferencesAsync get _prefs => SharedPreferencesAsync();

  static ThemeMode? _parse(String? value) => switch (value) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => null,
      };

  static String _serialize(ThemeMode mode) => switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      };

  /// Alleen voor tests: herstelt de default.
  static void resetForTests() => _mode.value = ThemeMode.system;
}
