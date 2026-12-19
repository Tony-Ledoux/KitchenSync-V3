import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Onboarding-lokale state (v0.1.36, geduide setup-flow):
///
/// - **per-user voltooiingsvlag** — de onboarding draait ééns per
///   account (éénmalige flow; terugkerende gebruikers zien haar niet);
/// - **per-huishouden banner-dismissal** — de dashboard-banner
///   "instellingen afmaken" (locaties/kindprofielen) mag per huishouden
///   weggezet worden en verdwijnt daarna op dat huishouden.
///
/// Zelfde patroon als [ApiConfig]/[AppTheme]/[CacheConfig]: static
/// in-memory state + `SharedPreferencesAsync` (geen method channel in
/// de tests — [SharedPreferencesAsyncPlatform.instance]). [changed]
/// verhoogt bij elke mutatie, zodat `MyApp` (de routing) en het
/// dashboard direct herbouwen.
class OnboardingPrefs {
  OnboardingPrefs._();

  static const String _completedKey = 'onboarding_completed_users';
  static const String _bannerKey = 'onboarding_banner_dismissed';

  static SharedPreferencesAsync get _prefs => SharedPreferencesAsync();

  static final ValueNotifier<int> _version = ValueNotifier(0);

  /// UI-listener: verandert bij `load()`/`markComplete()`/`dismissBanner()`.
  static Listenable get changed => _version;

  static Set<String> _completedUsers = {};
  static Set<String> _bannerDismissed = {};

  /// Ladt beide lijsten bij app-start (roep vanuit `main.dart`).
  static Future<void> load() async {
    final results = await Future.wait([
      _read(_completedKey),
      _read(_bannerKey),
    ]);
    _completedUsers = results[0];
    _bannerDismissed = results[1];
    _version.value++;
  }

  /// Alleen voor tests: [isComplete] geeft dan altijd `true` terug, zodat
  /// suites die de bestaande-user-flow testen (dashboard/instellingen)
  /// niet op de onboarding-flow terechtkomen. De flow zelf wordt apart
  /// gedekt (`onboarding_page_test.dart`).
  static bool _completeAllForTests = false;

  static void setCompleteAllForTests(bool value) {
    _completeAllForTests = value;
  }

  /// De onboarding-flow is voor dit account voltooid. `null`/onbekend =
  /// nog niet voltooid (de flow toont zich).
  static bool isComplete(String? email) {
    if (_completeAllForTests) return true;
    return _completedUsers.contains(_normalize(email));
  }

  static String _normalize(String? email) => (email ?? '').trim().toLowerCase();

  /// Markeert de flow als voltooid voor [email] (bewaard + herbouwt).
  static Future<void> markComplete(String email) async {
    final clean = _normalize(email);
    if (clean.isEmpty) return;
    _completedUsers = {..._completedUsers, clean};
    await _write(_completedKey, _completedUsers);
    _version.value++;
  }

  /// De dashboard-banner is voor dit huishouden weggezet.
  static bool isBannerDismissed(String householdId) =>
      _bannerDismissed.contains(householdId);

  /// Zet de banner per huishouden weg (bewaard + herbouwt).
  static Future<void> dismissBanner(String householdId) async {
    _bannerDismissed = {..._bannerDismissed, householdId};
    await _write(_bannerKey, _bannerDismissed);
    _version.value++;
  }

  /// Alleen voor tests: leegt de in-memory state (incl. de test-flag).
  static void resetForTests() {
    _completedUsers = {};
    _bannerDismissed = {};
    _completeAllForTests = false;
  }

  static Future<Set<String>> _read(String key) async {
    final raw = await _prefs.getString(key);
    if (raw == null) return {};
    try {
      final list = jsonDecode(raw) as List<dynamic>?;
      return (list ?? const <dynamic>[])
          .whereType<String>()
          .map((e) => e.toLowerCase())
          .toSet();
    } catch (_) {
      return {};
    }
  }

  static Future<void> _write(String key, Set<String> values) =>
      _prefs.setString(key, jsonEncode(values.toList()));
}
