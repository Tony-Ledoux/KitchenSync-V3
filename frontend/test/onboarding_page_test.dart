// Geduide setup-flow (v0.1.36): de drie stappen (huishouden →
// opslaglocaties → kindprofielen), elk overlaatsbaar, plus de routing
// van [MyApp] (onvoltooid → [OnboardingPage], voltooid → dashboard of
// instellingen). Zelfde test-infra als de overige suites: MockClient als
// valse gateway + in-memory [TokenStore] + in-memory
// [SharedPreferencesAsync] voor [OnboardingPrefs].
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/api_config.dart';
import 'package:frontend/core/data/onboarding_prefs.dart';
import 'package:frontend/core/data/token_backend.dart';
import 'package:frontend/core/data/token_store.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/onboarding/pages/onboarding_page.dart';
import 'package:frontend/features/settings/pages/settings_page.dart';
import 'package:frontend/app.dart';

const String _email = 'nieuwe@voorbeeld.be';

http.Response _json(int status, Object body) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

/// Login-payload zoals de auth-service die retourneert (o.a. na
/// `POST /auth/households`).
Map<String, dynamic> _loginPayload(
  List<Map<String, dynamic>> households,
) =>
    {
      'accessToken': 'access-1',
      'refreshToken': 'refresh-1',
      'user': {'id': 'u1', 'email': _email, 'name': 'Nieuw Gebruiker'},
      'households': households,
    };

Widget _app(Widget page) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo)),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('nl')],
      home: page,
    );

/// Sessie met **0 huishoudens** (nieuwe user) → de flow start bij de
/// huishoudensstap.
AuthService _auth0(http.Client client) {
  final auth = AuthService(
      ApiClient(client: client, store: TokenStore(InMemoryTokenBackend())));
  auth.session.apply(
      LoginResult(user: User(id: 'u1', email: _email, name: 'Nieuw Gebruiker'),
          households: const []));
  return auth;
}

/// Sessie met **één actief huishouden** (flow onderbroken na de
/// huishoudensstap) → de flow start bij de locatiestap.
AuthService _auth1(http.Client client) {
  final auth = AuthService(
      ApiClient(client: client, store: TokenStore(InMemoryTokenBackend())));
  auth.session.apply(LoginResult(
    user: const User(id: 'u1', email: _email, name: 'Nieuw Gebruiker'),
    households: const [
      Household(
        id: 'h1',
        name: 'Testhuis',
        role: HouseholdRole.owner,
        isCurrent: true,
      ),
    ],
  ));
  return auth;
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    ApiConfig.resetForTests();
    OnboardingPrefs.resetForTests();
  });

  tearDown(() {
    SharedPreferencesAsyncPlatform.instance = null;
    OnboardingPrefs.resetForTests();
  });

  // ── Stap 1: huishouden ─────────────────────────────────────────────────

  testWidgets('Stap 1 (0 huishoudens) toont beide opties + slippen',
      (tester) async {
    final client = MockClient((_) async =>
        _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'}));

    await tester.pumpWidget(_app(OnboardingPage(auth: _auth0(client))));
    await tester.pumpAndSettle();

    expect(find.text('Welkom bij KitchenSync'), findsOneWidget);
    expect(find.text('Nieuw huishouden aanmaken'), findsOneWidget);
    expect(find.text('Ik heb een uitnodiging'), findsOneWidget);
    expect(find.text('Slip over voor nu'), findsOneWidget);
    // Nog niet voltooid.
    expect(OnboardingPrefs.isComplete(_email), isFalse);
  });

  testWidgets('Slippen (stap 1) markeert de flow voltooid voor deze user',
      (tester) async {
    final client = MockClient((_) async =>
        _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'}));

    await tester.pumpWidget(_app(OnboardingPage(auth: _auth0(client))));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Slip over voor nu'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(OnboardingPrefs.isComplete(_email), isTrue);
    // Anders gespeld: zelfde entry (normalize = trim + lowercase).
    expect(OnboardingPrefs.isComplete('  NIEUWE@VOORBEELD.BE  '), isTrue);
  });

  testWidgets(
      'Huishouden aanmaken → sessie werkt bij + flow gaat naar de locatiestap',
      (tester) async {
    http.Request? postHousehold;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/auth/households') {
        postHousehold = request;
        final name =
            (jsonDecode(request.body) as Map<String, dynamic>)['name'];
        return _json(201, _loginPayload([
          {
            'householdId': 'h1',
            'name': name,
            'role': 'OWNER',
            'isCurrent': true,
          },
        ]));
      }
      if (request.method == 'GET' && path == '/stock/locations') {
        return _json(200, <Map<String, dynamic>>[]);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth0(client);

    await tester.pumpWidget(_app(OnboardingPage(auth: auth)));
    await tester.pumpAndSettle();

    // Dialoog openen, naam invullen, aanmaken.
    await tester.tap(find.text('Nieuw huishouden aanmaken'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byWidgetPredicate((w) =>
          w is TextField && w.decoration?.labelText == 'Naam van het huishouden'),
      'Het huishouden van Nieuw',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Aanmaken'));
    await tester.pumpAndSettle();

    expect(postHousehold, isNotNull);
    expect(auth.session.currentHousehold?.name, 'Het huishouden van Nieuw');
    // Nu op de locatiestap (geen huishoudensstap meer).
    expect(find.text('Waar bewaren jullie voedsel?'), findsOneWidget);
    expect(find.text('Nieuw huishouden aanmaken'), findsNothing);
    // Snackbar-bekrapping van de onboarding-page.
    expect(find.text('Huishouden aangemaakt — welkom!'), findsOneWidget);
  });

  // ── Stap 2: opslaglocaties ─────────────────────────────────────────────

  testWidgets('Stap 2 toont de drie standaardlocaties als keuzerijen',
      (tester) async {
    final client = MockClient((request) async {
      if (request.url.path == '/stock/locations') {
        return _json(200, <Map<String, dynamic>>[]);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });

    await tester.pumpWidget(_app(OnboardingPage(auth: _auth1(client))));
    await tester.pumpAndSettle();

    expect(find.text('Waar bewaren jullie voedsel?'), findsOneWidget);
    for (final name in ['IJskast', 'Diepvriezer', 'Keukenkast']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(find.widgetWithText(FilledButton, 'Standaardlocaties aanmaken'),
        findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Verder'), findsOneWidget);
  });

  testWidgets(
      'Standaardlocaties aanmaken: 3× POST met naam + type + fysieke ruimte',
      (tester) async {
    final created = <Map<String, dynamic>>[];
    final posts = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/stock/locations') {
        return _json(200, created);
      }
      if (request.method == 'POST' && path == '/stock/locations') {
        final body =
            Map<String, dynamic>.from(jsonDecode(request.body) as Map);
        posts.add(body);
        final id = 'loc-${created.length + 1}';
        created.add({
          'id': id,
          'householdId': 'h1',
          'name': body['name'],
          'type': body['type'],
          'physicalLocation': body['physicalLocation'],
        });
        return _json(201, created.last);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });

    await tester.pumpWidget(_app(OnboardingPage(auth: _auth1(client))));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Standaardlocaties aanmaken'));
    await tester.pumpAndSettle();

    expect(posts, hasLength(3));
    // Exact het contract uit API.md §6 (geen householdId in de body).
    expect(posts, containsAll([
      {'name': 'IJskast', 'type': 'IJSKAST', 'physicalLocation': 'Keuken'},
      {'name': 'Diepvriezer', 'type': 'DIEPVRIEZER', 'physicalLocation': 'Keuken'},
      {'name': 'Keukenkast', 'type': 'KAST', 'physicalLocation': 'Keuken'},
    ]));
    for (final body in posts) {
      expect(body.keys, isNot(contains('householdId')));
    }
    expect(find.text('3 locaties aangemaakt.'), findsOneWidget);
  });

  testWidgets('409 (dubbel) slaat die locatie over; de rest gaat door',
      (tester) async {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/stock/locations') {
        return _json(200, <Map<String, dynamic>>[]);
      }
      if (request.method == 'POST' && path == '/stock/locations') {
        final name = (jsonDecode(request.body) as Map)['name'];
        if (name == 'IJskast') {
          return _json(409, {
            'code': 'CONFLICT',
            'message': 'Deze locatie bestaat al in dit huishouden.',
          });
        }
        return _json(
            201, {'id': 'loc-x', 'householdId': 'h1', 'name': name});
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });

    await tester.pumpWidget(_app(OnboardingPage(auth: _auth1(client))));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Standaardlocaties aanmaken'));
    await tester.pumpAndSettle();

    expect(
        find.text('2 locaties aangemaakt — 1 locatie bestond al.'),
        findsOneWidget);
  });

  testWidgets('Al bestaande locatie: geen dubbele keuzerij, staat erboven',
      (tester) async {
    final client = MockClient((request) async {
      if (request.url.path == '/stock/locations') {
        return _json(200, [
          {
            'id': 'loc-ijs',
            'householdId': 'h1',
            'type': 'IJSKAST',
            'name': 'IJskast',
            'physicalLocation': 'Keuken',
          },
        ]);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });

    await tester.pumpWidget(_app(OnboardingPage(auth: _auth1(client))));
    await tester.pumpAndSettle();

    // In de "al aanwezig"-lijst …
    expect(find.text('Al aanwezig in "Testhuis"'), findsOneWidget);
    // … maar géén keuzerij er voor.
    expect(
      find.byWidgetPredicate((w) =>
          w is CheckboxListTile && (w.title as Text).data == 'IJskast'),
      findsNothing,
    );
    // De andere twee wél.
    expect(find.text('Diepvriezer'), findsOneWidget);
    expect(find.text('Keukenkast'), findsOneWidget);
  });

  // ── Stap 3: kindprofielen ──────────────────────────────────────────────

  testWidgets('Stap 3 toont kindprofielen + afsluiten', (tester) async {
    final client = MockClient((request) async {
      if (request.url.path == '/auth/households/h1/children') {
        return _json(200, <Map<String, dynamic>>[]);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });

    await tester.pumpWidget(_app(OnboardingPage(auth: _auth1(client))));
    await tester.pumpAndSettle();
    // Naar stap 3.
    await tester.tap(find.widgetWithText(FilledButton, 'Verder'));
    await tester.pumpAndSettle();

    expect(find.text('Kinderen in het huishouden?'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Kind toevoegen'),
        findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Naar het dashboard'),
        findsOneWidget);
  });

  testWidgets('Naar het dashboard markeert de flow voltooid', (tester) async {
    final client = MockClient((_) async =>
        _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'}));

    await tester.pumpWidget(_app(OnboardingPage(auth: _auth1(client))));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Verder'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Naar het dashboard'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(OnboardingPrefs.isComplete(_email), isTrue);
  });

  // ── Routing in [MyApp] ─────────────────────────────────────────────────

  testWidgets('MyApp: onvoltooid → OnboardingPage; na afsluit → instellingen',
      (tester) async {
    final client = MockClient((_) async =>
        _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'}));
    final auth = _auth0(client); // 0 huishoudens

    await tester.pumpWidget(MyApp(auth: auth));
    await tester.pumpAndSettle();

    // Onvoltooid → de flow, niet de instellingen.
    expect(find.byType(OnboardingPage), findsOneWidget);
    expect(find.byType(SettingsPage), findsNothing);

    // Afsluiten (slippen) → 0 huishoudens → direct de instellingen.
    await tester.tap(find.text('Slip over voor nu'));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.byType(OnboardingPage), findsNothing);
    // Volgende "start" (herbuild) toont de flow niet opnieuw.
    expect(OnboardingPrefs.isComplete(_email), isTrue);
  });
}
