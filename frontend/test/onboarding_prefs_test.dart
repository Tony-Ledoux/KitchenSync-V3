// Onboarding-lokale state (v0.1.36, geduide setup-flow): per-user
// voltooiingsvlag + per-huishouden banner-dismissal.
// Zelfde test-infra als data_cache_test.dart (InMemorySharedPreferencesAsync
// voor `SharedPreferencesAsync`, dus géén method channel in de tests).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'package:frontend/core/data/onboarding_prefs.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    OnboardingPrefs.resetForTests();
  });

  tearDown(() {
    SharedPreferencesAsyncPlatform.instance = null;
    OnboardingPrefs.resetForTests();
  });

  group('voltooiingsvlag (per user)', () {
    test('niet voltooid in de beginstate', () {
      expect(OnboardingPrefs.isComplete('tonyl@voorbeeld.be'), isFalse);
      expect(OnboardingPrefs.isComplete(null), isFalse);
      expect(OnboardingPrefs.isComplete(''), isFalse);
    });

    test('markComplete → isComplete (case-insensitief + trim)', () async {
      await OnboardingPrefs.markComplete('  TonyL@Voorbeeld.BE ');
      expect(OnboardingPrefs.isComplete('tonyl@voorbeeld.be'), isTrue);
      // Beide kanten van de normalisatie: opslag én query.
      expect(OnboardingPrefs.isComplete('TONYL@VOORBEELD.BE'), isTrue);
    });

    test('leeg e-mailadres → wordt niets bewaard', () async {
      await OnboardingPrefs.markComplete('   ');
      expect(OnboardingPrefs.isComplete(''), isFalse);
      final prefs = SharedPreferencesAsync();
      expect(await prefs.getString('onboarding_completed_users'), isNull);
    });

    test('wordt bewaard in prefs en hersteld na resetForTests + load',
        () async {
      await OnboardingPrefs.markComplete('a@voorbeeld.be');
      // Bewaarde waarde is leesbaar via de raw-prefs (JSON-lijst).
      final prefs = SharedPreferencesAsync();
      final raw = await prefs.getString('onboarding_completed_users');
      expect(raw, isNotNull);
      expect(jsonDecode(raw!), ['a@voorbeeld.be']);

      // Simuleer een appstart: in-memory state wissen en opnieuw laden.
      OnboardingPrefs.resetForTests();
      expect(OnboardingPrefs.isComplete('a@voorbeeld.be'), isFalse);
      await OnboardingPrefs.load();
      expect(OnboardingPrefs.isComplete('a@voorbeeld.be'), isTrue);
    });

    test('meerdere accounts onafhankelijk (per-gebruiker lijst)', () async {
      await OnboardingPrefs.markComplete('a@voorbeeld.be');
      expect(OnboardingPrefs.isComplete('a@voorbeeld.be'), isTrue);
      // Een ander account op hetzelfde apparaat is nog níét voltooid.
      expect(OnboardingPrefs.isComplete('b@voorbeeld.be'), isFalse);
    });

    test('changed meldt luisteraars bij markComplete', () async {
      var ticks = 0;
      OnboardingPrefs.changed.addListener(() => ticks++);
      await OnboardingPrefs.markComplete('a@voorbeeld.be');
      expect(ticks, 1);
    });
  });

  group('banner-dismissal (per huishouden)', () {
    test('niet weggezet in de beginstate', () {
      expect(OnboardingPrefs.isBannerDismissed('h1'), isFalse);
    });

    test('dismissBanner is per huishouden', () async {
      await OnboardingPrefs.dismissBanner('h1');
      expect(OnboardingPrefs.isBannerDismissed('h1'), isTrue);
      // Ander huishouden is onbeweerd → banner toont zich er nog.
      expect(OnboardingPrefs.isBannerDismissed('h2'), isFalse);
    });

    test('wordt bewaard in prefs en hersteld na resetForTests + load',
        () async {
      await OnboardingPrefs.dismissBanner('h1');
      final prefs = SharedPreferencesAsync();
      final raw = await prefs.getString('onboarding_banner_dismissed');
      expect(raw, isNotNull);
      expect(jsonDecode(raw!), ['h1']);

      OnboardingPrefs.resetForTests();
      expect(OnboardingPrefs.isBannerDismissed('h1'), isFalse);
      await OnboardingPrefs.load();
      expect(OnboardingPrefs.isBannerDismissed('h1'), isTrue);
    });

    test('changed meldt luisteraars bij dismissBanner', () async {
      var ticks = 0;
      OnboardingPrefs.changed.addListener(() => ticks++);
      await OnboardingPrefs.dismissBanner('h1');
      expect(ticks, 1);
    });
  });
}
