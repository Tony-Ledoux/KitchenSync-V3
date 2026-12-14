import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/api_config.dart';
import 'package:frontend/core/data/token_backend.dart';
import 'package:frontend/core/data/token_store.dart';
import 'package:frontend/features/ai/pages/ai_settings_page.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';

/// Tests voor de AI-instellingenpagina (API.md §8, v0.1.21): OWNER
/// beheert (formulier + bewaren + wissen), MEMBER kijkt (read-only).
/// Zelfde harness als [household_test.dart]: [MockClient] als valse
/// gateway + in-memory [TokenStore].
http.Response _json(int status, Object body) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

User _me() => const User(
      id: 'u1',
      email: 'tonyl@voorbeeld.be',
      name: 'Tony Lievens',
    );

AuthService _auth(http.Client client,
        {HouseholdRole role = HouseholdRole.owner}) {
  final auth = AuthService(
      ApiClient(client: client, store: TokenStore(InMemoryTokenBackend())));
  auth.session.apply(LoginResult(
    user: _me(),
    households: [
      Household(
        id: 'h1',
        name: 'Testhuis',
        role: role,
        isCurrent: true,
      ),
    ],
  ));
  return auth;
}

/// De scrollbare lijst van de pagina zelf. [scrollUntilVisible] rolt
/// anders de EERSTE `Scrollable` in de boom — en de model-dropdown bevat
/// een eigen (gesloten) `ListView`, dus twee `Scrollable`s.
Finder _pageScrollable() => find
    .descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable))
    .first;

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

void main() {
  setUp(() => ApiConfig.resetForTests());

  // ── OWNER ─────────────────────────────────────────────────────────────

  testWidgets('OWNER: ingestelde AI toont URL, model, keyPreview en bewaren',
      (tester) async {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/ai/settings') {
        return _json(200, {
          'configured': true,
          'baseUrl': 'https://api.openai.com/v1',
          'model': 'gpt-4o',
          'keyPreview': '••••1234',
        });
      }
      if (request.method == 'GET' && path == '/ai/models') {
        return _json(200, [
          {'id': 'gpt-4o'},
          {'id': 'gpt-4o-mini'},
        ]);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(AiSettingsPage(auth: auth)));
    await tester.pumpAndSettle();

    // Status + opgeslagen waarden.
    expect(find.text('AI ingesteld'), findsOneWidget);
    expect(find.text('https://api.openai.com/v1'), findsOneWidget);
    // De ruwe key is er **niet** — hoogstens de preview.
    expect(find.textContaining('sk-'), findsNothing);
    expect(
        find.text('••••1234 is opgeslagen — laat dit veld leeg om de huidige key te behouden.'),
        findsOneWidget);
    // OWNER-acties aanwezig (de wissen-knop zit onder de vouw → scrollen;
    // de finder is uniek op de knop, want de sectiekop heeft dezelfde tekst).
    expect(find.text('Bewaren'), findsOneWidget);
    final deleteButton =
        find.widgetWithText(OutlinedButton, 'Instelling wissen');
    await tester.scrollUntilVisible(deleteButton, 100,
        scrollable: _pageScrollable());
    expect(deleteButton, findsOneWidget);
    // Modellenlijst (GET /ai/models) → dropdown. Opmerking: de widget is
    // `DropdownButtonFormField<String>` — de finder moet de generische
    // parameter meenemen, want `find.byType` vergelijkt de `runtimeType`.
    expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
  });

  testWidgets('OWNER: eerste opslaan stuurt PUT {baseUrl, apiKey} → succes',
      (tester) async {
    http.Request? putRequest;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/ai/settings') {
        return _json(200, {
          'configured': true,
          'baseUrl': 'https://api.openai.com/v1',
          'model': '',
          'keyPreview': '••••1234',
        });
      }
      if (request.method == 'PUT' && path == '/ai/settings') {
        putRequest = request;
        return _json(200, {
          'configured': true,
          'baseUrl': 'https://api.openai.com/v1',
          'model': 'gpt-4o-mini',
          'keyPreview': '••••1234',
        });
      }
      if (request.method == 'GET' && path == '/ai/models') {
        return _json(200, [
          {'id': 'gpt-4o'},
          {'id': 'gpt-4o-mini'},
        ]);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(AiSettingsPage(auth: auth)));
    await tester.pumpAndSettle();

    // Velden: Base-URL, API-key, Model (volgorde in de pagina).
    await tester.enterText(find.byType(TextField).at(0),
        'https://api.openai.com/v1');
    await tester.enterText(find.byType(TextField).at(1), 'sk-abcdef1234');
    await tester.pump();

    await tester.tap(find.widgetWithText(FilledButton, 'Bewaren'));
    await tester.pumpAndSettle();

    // De PUT bevat de nieuwe key + URL; model leeg = provider-default.
    final body = jsonDecode(putRequest!.body) as Map<String, dynamic>;
    expect(body['baseUrl'], 'https://api.openai.com/v1');
    expect(body['apiKey'], 'sk-abcdef1234');
    // Succes + key-veld leeg (write-only: de server geeft hem nooit terug).
    expect(find.text('AI-instellingen opgeslagen.'), findsOneWidget);
    expect(find.text('••••1234 is opgeslagen'), findsNothing);
    expect(find.text('••••1234 is opgeslagen — laat dit veld leeg om de huidige key te behouden.'), findsOneWidget);
  });

  testWidgets('OWNER: URL zonder scheme wordt lokaal afgekeurd (geen PUT)',
      (tester) async {
    bool putCalled = false;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/ai/settings') {
        return _json(200, {
          'configured': false,
          'baseUrl': null,
          'model': null,
          'keyPreview': null,
        });
      }
      if (request.method == 'PUT' && path == '/ai/settings') {
        putCalled = true;
        return _json(200, {
          'configured': true,
          'baseUrl': 'api.openai.com',
          'model': null,
          'keyPreview': null,
        });
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(AiSettingsPage(auth: auth)));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), 'api.openai.com');
    await tester.enterText(find.byType(TextField).at(1), 'sk-abcdef1234');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Bewaren'));
    await tester.pumpAndSettle();

    expect(putCalled, isFalse);
    expect(
        find.text('De base-URL moet beginnen met http:// of https:// (bv. https://api.openai.com/v1).'),
        findsOneWidget);
  });

  testWidgets('OWNER: serverfout bij bewaren toont de contract-melding',
      (tester) async {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/ai/settings') {
        return _json(200, {
          'configured': false,
          'baseUrl': null,
          'model': null,
          'keyPreview': null,
        });
      }
      if (request.method == 'PUT' && path == '/ai/settings') {
        return _json(400, {
          'code': 'VALIDATION_ERROR',
          'message': 'De API-key is verplicht bij het eerste opslaan.',
        });
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(AiSettingsPage(auth: auth)));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0),
        'https://api.openai.com/v1');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Bewaren'));
    await tester.pumpAndSettle();

    // De contract-melding staat inline (foutbox) én in de snackbar.
    expect(
        find.text('De API-key is verplicht bij het eerste opslaan.'),
        findsNWidgets(2));
  });

  testWidgets('OWNER: instelling wissen → bevestiging → DELETE → niet-geconfigureerd',
      (tester) async {
    bool deleted = false;
    bool deleteCalled = false;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/ai/settings') {
        if (deleted) {
          return _json(200, {
            'configured': false,
            'baseUrl': null,
            'model': null,
            'keyPreview': null,
          });
        }
        return _json(200, {
          'configured': true,
          'baseUrl': 'https://api.openai.com/v1',
          'model': 'gpt-4o',
          'keyPreview': '••••1234',
        });
      }
      if (request.method == 'DELETE' && path == '/ai/settings') {
        deleteCalled = true;
        deleted = true;
        return http.Response('', 204);
      }
      if (request.method == 'GET' && path == '/ai/models') {
        return _json(200, [
          {'id': 'gpt-4o'},
        ]);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(AiSettingsPage(auth: auth)));
    await tester.pumpAndSettle();
    expect(find.text('AI ingesteld'), findsOneWidget);

    final deleteButton =
        find.widgetWithText(OutlinedButton, 'Instelling wissen');
    await tester.scrollUntilVisible(deleteButton, 100,
        scrollable: _pageScrollable());
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();
    expect(find.text('AI-instelling wissen?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Wissen'));
    await tester.pumpAndSettle();

    expect(deleteCalled, isTrue);
    expect(find.text('AI-instelling gewist.'), findsOneWidget);
    expect(find.text('Nog niet ingesteld'), findsOneWidget);
  });

  testWidgets('OWNER: models-fout → model-veld valt terug op vrije tekst',
      (tester) async {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/ai/settings') {
        return _json(200, {
          'configured': true,
          'baseUrl': 'https://api.openai.com/v1',
          'model': 'gpt-4o',
          'keyPreview': '••••1234',
        });
      }
      if (request.method == 'GET' && path == '/ai/models') {
        return _json(502, {
          'code': 'LLM_UPSTREAM_ERROR',
          'message': 'De provider reageerde niet. Controleer de base-URL en de API-key.',
        });
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client);

    await tester.pumpWidget(_app(AiSettingsPage(auth: auth)));
    await tester.pumpAndSettle();

    // Geen dropdown — de fout + retry staan er wel. De provider-melding
    // staat in de helper-tekst én in de snackbar.
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(
        find.text('De provider reageerde niet. Controleer de base-URL en de API-key.'),
        findsNWidgets(2));
    expect(find.text('Opnieuw proberen'), findsOneWidget);
  });

  // ── MEMBER (read-only) ─────────────────────────────────────────────────

  testWidgets('MEMBER: leest de instelling, geen bewaren/wissen',
      (tester) async {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/ai/settings') {
        return _json(200, {
          'configured': true,
          'baseUrl': 'https://api.openai.com/v1',
          'model': 'gpt-4o',
          'keyPreview': '••••1234',
        });
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client, role: HouseholdRole.member);

    await tester.pumpWidget(_app(AiSettingsPage(auth: auth)));
    await tester.pumpAndSettle();

    expect(find.text('AI ingesteld'), findsOneWidget);
    expect(
        find.text('De eigenaar van dit huishouden beheert de AI-instellingen. Je kunt de AI hier wel gebruiken.'),
        findsOneWidget);
    // Geen OWNER-acties.
    expect(find.text('Bewaren'), findsNothing);
    expect(find.text('Instelling wissen'), findsNothing);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('MEMBER: nog niet ingesteld → duidelijke melding',
      (tester) async {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/ai/settings') {
        return _json(200, {
          'configured': false,
          'baseUrl': null,
          'model': null,
          'keyPreview': null,
        });
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _auth(client, role: HouseholdRole.member);

    await tester.pumpWidget(_app(AiSettingsPage(auth: auth)));
    await tester.pumpAndSettle();

    expect(find.text('Nog niet ingesteld'), findsOneWidget);
    expect(
        find.text('De eigenaar van dit huishouden beheert de AI-instellingen. De AI is nog niet geconfigureerd.'),
        findsOneWidget);
  });
}
