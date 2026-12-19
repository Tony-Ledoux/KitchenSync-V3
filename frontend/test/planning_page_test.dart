import 'dart:async';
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
import 'package:frontend/core/widgets/app_card.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/planning/pages/planning_page.dart';

/// Tests voor de Planning-pagina (API.md §5, v0.1.33):
///
/// - [PlanningPage]: weekoverview (maaltijden, verjaardag, afwezigheid),
///   leeg/fout-state, weeknavigatie.
/// - [DayDetailSheet] (via een dagkaart-tik): maaltijd kiezen/verwijderen +
///   aanwezigheid instellen.
/// - [MenuProposalSheet] (via de "Genereer weekmenu"-FAB): motor-keuze →
///   genereren → voorstel → "Pas toe" (`apply`), incl. de AI-motor
///   (`/ai/suggest-menu` + `X-Request-Id` + per-dag `reason`), de
///   "alsnog een dessert?"-vraag bij een afwezige jarige, en annulering.
///
/// Zelfde harness als de overige feature-tests: [MockClient] als valse
/// gateway + in-memory [TokenStore] (geen platform-plugins).
http.Response _json(int status, Object body) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

/// Het JSON-body van een ingevangen request (de MockClient levert een
/// [http.BaseRequest] op; het `body`-getter staat op [http.Request]).
Map<String, dynamic> _bodyJson(http.BaseRequest request) =>
    jsonDecode((request as http.Request).body) as Map<String, dynamic>;

/// [find.text] begrensd tot binnen de (bottom)sheet: de onderliggende
/// pagina (het weekoverzicht) staat nog in de tree en toont dezelfde
/// gerecht-namen — zonder scoping telt de finder die dubbel mee.
Finder _sheetText(String text) =>
    find.descendant(of: find.byType(BottomSheet), matching: find.text(text));

/// De week die de (valse) planning-service teruggeeft (7 dagen vanaf
/// 2026-12-21): maaltijden, een verjaardag (Tom, ma) en een
/// verjaardag-afwezigheidsdag (Finn, wo) met een dessert.
Map<String, dynamic> _week() => {
      'from': '2026-12-21',
      'days': [
        {
          'date': '2026-12-21',
          'main': {
            'id': 'm1',
            'date': '2026-12-21',
            'recipeId': 'r-main-1',
            'recipeSnapshotName': 'Kip met groenten',
            'type': 'MAIN',
          },
          'dessert': null,
          'birthday': ['u1'],
          'birthdayAbsent': false,
          'present': ['u1', 'u2', 'c1'],
          'absent': <String>[],
        },
        {
          'date': '2026-12-22',
          'main': null,
          'dessert': null,
          'birthday': <String>[],
          'birthdayAbsent': false,
          'present': ['u1', 'u2'],
          'absent': ['c1'],
        },
        {
          'date': '2026-12-23',
          'main': {
            'id': 'm3',
            'date': '2026-12-23',
            'recipeId': 'r-main-2',
            'recipeSnapshotName': 'Pasta bolognese',
            'type': 'MAIN',
          },
          'dessert': {
            'id': 'm4',
            'date': '2026-12-23',
            'recipeId': 'r-dess-1',
            'recipeSnapshotName': 'Appeltaart',
            'type': 'DESSERT',
          },
          'birthday': ['c1'],
          'birthdayAbsent': true,
          'present': ['u1', 'u2'],
          'absent': ['c1'],
        },
        for (final d in ['2026-12-24', '2026-12-25', '2026-12-26', '2026-12-27'])
          {
            'date': d,
            'main': null,
            'dessert': null,
            'birthday': <String>[],
            'birthdayAbsent': false,
            'present': <String>[],
            'absent': <String>[],
          }
      ],
    };

/// De huishouden-leden + kindprofielen (API.md §3) voor de profiel-namen.
Map<String, dynamic> _members() => {
      'members': [
        {
          'userId': 'u1',
          'email': 'tom@voorbeeld.be',
          'name': 'Tom',
          'role': 'OWNER',
          'allergens': <String>[],
          'avoidProducts': <String>[],
          'birthDate': '1985-12-21',
        },
        {
          'userId': 'u2',
          'email': 'sara@voorbeeld.be',
          'name': 'Sara',
          'role': 'MEMBER',
          'allergens': <String>[],
          'avoidProducts': <String>[],
          'birthDate': null,
        },
      ],
    };

List<Map<String, dynamic>> _children() => [
      {
        'childId': 'c1',
        'name': 'Finn',
        'birthDate': '2016-12-23',
        'allergens': <String>[],
        'avoidProducts': <String>[],
        'scheduleRef': null,
      },
    ];

/// Het weekmenu-voorstel (zelfde vorm als §5 `WeekMenuProposal`): een dag
/// met alleen hoofdgerecht, een verjaardag-afwezigheidsdag met dessert, en
/// lege dagen.
Map<String, dynamic> _proposal({bool withReason = false}) => {
      'from': '2026-12-21',
      'safeCount': 5,
      'excludedCount': 3,
      'days': [
        {
          'date': '2026-12-21',
          'main': {
            'recipeId': 'r-a',
            'name': 'Kip met groenten',
            'score': 4.2,
          },
          'dessert': null,
          'birthday': <String>[],
          'birthdayAbsent': false,
          'warnings': <String>[],
          if (withReason)
            'reason': 'Tom waardeert kip het meest; veilig voor allebei.',
        },
        {
          'date': '2026-12-22',
          'main': {
            'recipeId': 'r-b',
            'name': 'Pasta bolognese',
            'score': 3.8,
          },
          'dessert': null,
          'birthday': <String>[],
          'birthdayAbsent': false,
          'warnings': <String>[],
          if (withReason) 'reason': 'Restjes-pasta: eenvoudig op dinsdag.',
        },
        {
          'date': '2026-12-23',
          'main': {
            'recipeId': 'r-c',
            'name': 'Gevulde paprika',
            'score': 3.1,
          },
          'dessert': {
            'recipeId': 'r-dess',
            'name': 'Verjaardagstaart',
            'score': 3.0,
          },
          'birthday': ['c1'],
          'birthdayAbsent': true,
          'warnings': <String>[],
          if (withReason)
            'reason': 'Finn is jarig (afwezig); dessert als attentie.',
        },
        for (final d in ['2026-12-24', '2026-12-25', '2026-12-26', '2026-12-27'])
          {
            'date': d,
            'main': null,
            'dessert': null,
            'birthday': <String>[],
            'birthdayAbsent': false,
            'warnings': ['geen veilig hoofdgerecht gevonden'],
          }
      ],
    };

Widget _app(Widget home) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo)),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('nl')],
      // De [Scaffold] levert de ScaffoldMessenger-receiver voor
      // [AppSnackbar] (in de app staat [PlanningPage] ook in een
      // Scaffold).
      home: Scaffold(body: home),
    );

/// AuthService met één actief huishouden (h1) — [PlanningPage] gebruikt
/// [AuthService.api] voor alle calls.
AuthService _auth(http.Client client) {
  final auth = AuthService(
      ApiClient(client: client, store: TokenStore(InMemoryTokenBackend())));
  auth.session.apply(LoginResult(
    user: const User(
      id: 'u1',
      email: 'tonyl@voorbeeld.be',
      name: 'Tony Lievens',
    ),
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

/// De read-only routes die [PlanningPage] in `initState` laadt (week,
/// leden, kinderen, AI-instelling) en die [MenuProposalSheet] laadt
/// (per-dag aanwezigheid voor de "Afwezigheden deze week"-sectie).
/// [aiAvailable] bepaalt of de AI-motor in het voorstelscherm zichtbaar
/// is.
http.Response? _baseRoute(http.BaseRequest request, bool aiAvailable) {
  final path = request.url.path;
  if (request.method == 'GET' && path == '/planning/week') {
    return _json(200, _week());
  }
  if (request.method == 'GET' && path == '/planning/presence') {
    // Spiegelt de week-fixture: Finn (c1) staat di + wo afwezig.
    return _json(200, [
      {'date': '2026-12-21', 'absent': <String>[]},
      {'date': '2026-12-22', 'absent': ['c1']},
      {'date': '2026-12-23', 'absent': ['c1']},
      {'date': '2026-12-24', 'absent': <String>[]},
      {'date': '2026-12-25', 'absent': <String>[]},
      {'date': '2026-12-26', 'absent': <String>[]},
      {'date': '2026-12-27', 'absent': <String>[]},
    ]);
  }
  if (request.method == 'GET' && path == '/auth/households/h1/members') {
    return _json(200, _members());
  }
  if (request.method == 'GET' && path == '/auth/households/h1/children') {
    return _json(200, _children());
  }
  if (request.method == 'GET' && path == '/ai/settings') {
    return _json(200, {
      'configured': aiAvailable,
      'baseUrl': null,
      'model': null,
      'keyPreview': null,
    });
  }
  return null;
}

/// Bouwt een [AuthService] met een [MockClient] die de standaard-read-routes
/// (week/leden/kinderen/AI) + [extra] (test-specifieke routes; `null` =
/// de default-routes) afhandelt. [extra] mag async zijn (bv. een
/// Completer-gate voor annuleringstests).
AuthService _authWith(
    bool aiAvailable,
    [FutureOr<http.Response?> Function(http.BaseRequest request)? extra]) {
  final client = MockClient((request) async {
    if (extra != null) {
      final r = await extra(request);
      if (r != null) return r;
    }
    return _baseRoute(request, aiAvailable) ??
        _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
  });
  return _auth(client);
}

void main() {
  setUp(() => ApiConfig.resetForTests());

  // ── Weekoverzicht ─────────────────────────────────────────────────────

  testWidgets('weekoverview toont maaltijden, verjaardag en afwezigheid',
      (tester) async {
    final auth = _authWith(false);
    await tester.pumpWidget(_app(PlanningPage(auth: auth)));
    await tester.pumpAndSettle();

    // Venster-label (vanaf mock-week 2026-12-21).
    expect(find.text('ma 21 dec – zo 27 dec'), findsOneWidget);
    // Geplande maaltijden.
    expect(find.text('Kip met groenten'), findsOneWidget);
    expect(find.text('Pasta bolognese'), findsOneWidget);
    expect(find.text('Appeltaart'), findsOneWidget);
    // Verjaardags-badges (namen via de profiel-lijst).
    expect(find.text('Tom'), findsOneWidget); // ma (u1)
    expect(find.text('Finn'), findsOneWidget); // wo (c1)
    // Afwezigheids-rijen (Finn staat di + wo afwezig).
    expect(find.text('Afwezig: Finn'), findsNWidgets(2));
    // Verjaardag + afwezig → de attentic-rij op de wo.
    expect(find.text('De jarige is die dag afwezig.'), findsOneWidget);
    // De "Genereer weekmenu"-FAB staat klaar.
    expect(
        find.widgetWithText(FloatingActionButton, 'Genereer weekmenu'),
        findsOneWidget);
    // Geen laad-/foutstate meer.
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('lege week → leeg-state + Genereer-weekmenu FAB', (tester) async {
    final auth = _authWith(false, (request) {
      if (request.method == 'GET' && request.url.path == '/planning/week') {
        return _json(200, {'from': '2026-12-21', 'days': <dynamic>[]});
      }
      return null;
    });
    await tester.pumpWidget(_app(PlanningPage(auth: auth)));
    await tester.pumpAndSettle();

    expect(find.text('Nog geen planning.'), findsOneWidget);
    expect(find.text('Genereer een weekmenu om te starten.'), findsOneWidget);
    expect(
        find.widgetWithText(FloatingActionButton, 'Genereer weekmenu'),
        findsOneWidget);
  });

  testWidgets('week laden mislukt → fout + "Opnieuw proberen"', (tester) async {
    final auth = _authWith(false, (request) {
      if (request.method == 'GET' && request.url.path == '/planning/week') {
        return _json(500, {
          'code': 'INTERNAL',
          'message': 'De planning-service is niet bereikbaar.',
        });
      }
      return null;
    });
    await tester.pumpWidget(_app(PlanningPage(auth: auth)));
    await tester.pumpAndSettle();

    expect(
        find.text('De planning-service is niet bereikbaar.'), findsOneWidget);
    expect(
        find.widgetWithText(FilledButton, 'Opnieuw proberen'), findsOneWidget);
    // Bij een fout staat de FAB níét (geen week om te tonen).
    expect(find.widgetWithText(FloatingActionButton, 'Genereer weekmenu'),
        findsNothing);
  });

  testWidgets('weeknavigatie (◀ ▶) verschuift het 7-daags venster',
      (tester) async {
    var weekCalls = 0;
    final auth = _authWith(false, (request) {
      if (request.method == 'GET' && request.url.path == '/planning/week') {
        weekCalls++;
        return _json(200, _week());
      }
      return null;
    });
    await tester.pumpWidget(_app(PlanningPage(auth: auth)));
    await tester.pumpAndSettle();
    expect(weekCalls, 1);

    // Volgende week → opnieuw `GET /planning/week`.
    await tester.tap(find.byTooltip('Volgende week'));
    await tester.pumpAndSettle();
    expect(weekCalls, 2);
    // Vorige week → terug.
    await tester.tap(find.byTooltip('Vorige week'));
    await tester.pumpAndSettle();
    expect(weekCalls, 3);
  });

  // ── Dag-detail: maaltijd + aanwezigheid ───────────────────────────────

  testWidgets('dag openen → dessert kiezen → POST /planning/meals',
      (tester) async {
    http.BaseRequest? createRequest;
    final auth = _authWith(false, (request) {
      final path = request.url.path;
      // Recepten voor de dessert-keuze (ma 2026-12-21, type DESSERT).
      if (request.method == 'GET' && path == '/planning/suggestions') {
        return _json(200, [
          {'recipeId': 'r-dess-1', 'name': 'Appeltaart', 'score': 4.0},
          {'recipeId': 'r-dess-2', 'name': 'Brownies', 'score': 3.5},
        ]);
      }
      // Maaltijd aanmaken.
      if (request.method == 'POST' && path == '/planning/meals') {
        createRequest = request;
        return _json(201, {
          'id': 'm-new',
          'date': '2026-12-21',
          'recipeId': 'r-dess-1',
          'recipeSnapshotName': 'Appeltaart',
          'type': 'DESSERT',
        });
      }
      return null;
    });
    await tester.pumpWidget(_app(PlanningPage(auth: auth)));
    await tester.pumpAndSettle();

    // De maandag-kaart openen (via het geplande hoofdgerecht).
    await tester.tap(find.text('Kip met groenten'));
    await tester.pumpAndSettle();

    // Dag-detail: hoofdgerecht staat er al; "Voeg dessert toe" is er.
    expect(find.text('Hoofdgerecht'), findsOneWidget);
    expect(find.text('Dessert'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Voeg dessert toe'),
        findsOneWidget);

    // Dessert kiezen → de recept-picker.
    await tester.tap(find.widgetWithText(FilledButton, 'Voeg dessert toe'));
    await tester.pumpAndSettle();
    expect(find.text('Hoofdgerecht kiezen'), findsNothing);
    expect(find.text('Dessert kiezen'), findsOneWidget);
    expect(find.text('Appeltaart'), findsWidgets); // lijst + (mogelijk) elders
    expect(find.text('Brownies'), findsOneWidget);

    // Een recept kiezen → maaltijd aanmaken.
    await tester.tap(find.text('Brownies'));
    await tester.pumpAndSettle();

    // De request heeft de juiste body (date, recipeId, uppercase type).
    final body = _bodyJson(createRequest!);
    expect(body['date'], '2026-12-21');
    expect(body['recipeId'], 'r-dess-2');
    expect(body['type'], 'DESSERT');
    // Succes-snackbar + de sheet/picker zijn gesloten.
    expect(
        find.text('Dessert voor 2026-12-21 gepland.'), findsOneWidget);
    expect(find.text('Dessert kiezen'), findsNothing);
  });

  testWidgets(
      'dag openen → afwezigheden instellen → PATCH /planning/presence',
      (tester) async {
    http.BaseRequest? patchRequest;
    final auth = _authWith(false, (request) {
      final path = request.url.path;
      if (request.method == 'PATCH' &&
          path == '/planning/presence/2026-12-22') {
        patchRequest = request;
        return _json(200, {
          'date': '2026-12-22',
          'absent': <String>[],
        });
      }
      return null;
    });
    await tester.pumpWidget(_app(PlanningPage(auth: auth)));
    await tester.pumpAndSettle();

    // De dinsdag-kaart openen (geen maaltijd → de datum-label tikken).
    await tester.tap(find.text('di 22 dec'));
    await tester.pumpAndSettle();

    // Afwezigheden: Finn (c1) staat afwezig (checkbox gecheckt),
    // Tom/Sara niet.
    expect(find.text('Afwezigheden'), findsOneWidget);
    expect(
        (find
                .widgetWithText(CheckboxListTile, 'Tom')
                .evaluate()
                .single
                .widget as CheckboxListTile)
            .value,
        isFalse); // Tom is aanwezig.
    // Finn staat afwezig → zijn checkbox is gecheckt.
    expect(
        (find
                .widgetWithText(CheckboxListTile, 'Finn')
                .evaluate()
                .single
                .widget as CheckboxListTile)
            .value,
        isTrue);

    // "Afwezigheden opslaan" is eerst uit (nog niets gewijzigd).
    final saveButton =
        find.widgetWithText(FilledButton, 'Afwezigheden opslaan');
    expect(saveButton, findsOneWidget);
    expect((saveButton.evaluate().single.widget as FilledButton).onPressed,
        isNull);

    // Finn unchecked → iedereen aanwezig → opslaan.
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Finn'));
    await tester.pumpAndSettle();
    expect(
        (find.widgetWithText(FilledButton, 'Afwezigheden opslaan').evaluate().single
            .widget as FilledButton).onPressed, isNotNull);

    await tester
        .tap(find.widgetWithText(FilledButton, 'Afwezigheden opslaan'));
    await tester.pumpAndSettle();

    // De request stuurt de **volledige vervanging** (nu niemand afwezig).
    final body = _bodyJson(patchRequest!);
    expect(body['absentProfileIds'], <String>[]);
    expect(find.text('Afwezigheden opgeslagen.'), findsOneWidget);
  });

  testWidgets('dag openen → maaltijd verwijderen → DELETE /planning/meals',
      (tester) async {
    String? deletedPath;
    final auth = _authWith(false, (request) {
      final path = request.url.path;
      if (request.method == 'DELETE' && path.startsWith('/planning/meals/')) {
        deletedPath = path;
        return http.Response('', 204);
      }
      return null;
    });
    await tester.pumpWidget(_app(PlanningPage(auth: auth)));
    await tester.pumpAndSettle();

    // Wo-kaart openen (Pasta + Appeltaart) en het hoofdgerecht verwijderen.
    await tester.tap(find.text('Pasta bolognese'));
    await tester.pumpAndSettle();

    // "Verwijder" → bevestigingsdialoog.
    await tester.tap(find.widgetWithText(TextButton, 'Verwijder').first);
    await tester.pumpAndSettle();
    expect(find.text('Maaltijd verwijderen?'), findsOneWidget);
    await tester
        .tap(find.widgetWithText(FilledButton, 'Verwijderen'));
    await tester.pumpAndSettle();

    // Het hoofdgerecht (m3) is verwijderd; succes-snackbar.
    expect(deletedPath, '/planning/meals/m3');
    expect(find.text('"Pasta bolognese" verwijderd.'), findsOneWidget);
  });

  // ── Weekmenu-voorstel: basis (deterministisch) ────────────────────────

  testWidgets('genereer (basis) → voorstel → "Pas toe" → apply', (tester) async {
    http.BaseRequest? generateRequest;
    http.BaseRequest? applyRequest;
    final auth = _authWith(false, (request) {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/planning/week-menu') {
        generateRequest = request;
        return _json(200, _proposal());
      }
      if (request.method == 'POST' && path == '/planning/week-menu/apply') {
        applyRequest = request;
        return _json(200, {
          'from': '2026-12-21',
          'meals': [
            {
              'id': 'm1',
              'date': '2026-12-21',
              'recipeId': 'r-a',
              'recipeSnapshotName': 'Kip met groenten',
              'type': 'MAIN',
            }
          ],
        });
      }
      return null;
    });
    await tester.pumpWidget(_app(PlanningPage(auth: auth)));
    await tester.pumpAndSettle();

    // De "Genereer weekmenu"-FAB opent het voorstelscherm.
    await tester.tap(
        find.widgetWithText(FloatingActionButton, 'Genereer weekmenu'));
    await tester.pumpAndSettle();

    // Motor-keuze: basis geselecteerd, géén AI-kaart (geen AI-instelling).
    expect(find.text('Nieuw weekmenu'), findsOneWidget);
    expect(find.text('Basis (deterministisch)'), findsOneWidget);
    expect(find.text('AI'), findsNothing);

    // Genereer (basis-motor) → POST /planning/week-menu.
    await tester.tap(find.widgetWithText(FilledButton, 'Genereer'));
    await tester.pumpAndSettle();

    final genBody = _bodyJson(generateRequest!);
    expect(genBody.containsKey('from'), isTrue);

    // Voorstel-fase: de dagen + gerechten + veiligheid-hint (de
    // sheet-scope telt de weekview-achtergrond niet mee).
    expect(find.textContaining('Voorstel:'), findsOneWidget);
    expect(_sheetText('Kip met groenten'), findsOneWidget);
    expect(_sheetText('Verjaardagstaart'), findsOneWidget);
    expect(find.textContaining('3 recepten uitgesloten'), findsOneWidget);
    // De "Pas toe"-knop staat klaar.
    expect(find.widgetWithText(FilledButton, 'Pas toe'), findsOneWidget);

    // Pas toe → POST /planning/week-menu/apply.
    await tester.tap(find.widgetWithText(FilledButton, 'Pas toe'));
    await tester.pumpAndSettle();

    final applyBody = _bodyJson(applyRequest!);
    expect(applyBody['from'], '2026-12-21');
    final days = (applyBody['days'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .toList();
    // 3 hoofdgerechten (ma, di, wo) + het wo-dessert (jarige afwezig, maar
    // onbeantwoord → standaard houden) = 4 maaltijden.
    expect(days, hasLength(4));
    expect(
        days.first['recipeId'], 'r-a'); // ma hoofdgerecht
    // Succes + de sheet is gesloten.
    expect(find.text('Weekmenu gepland.'), findsOneWidget);
    expect(find.text('Nieuw weekmenu'), findsNothing);
  });

  testWidgets(
      'genereer (basis) mislukt → contract-fout inline, géén voorstel, sheet blijft open',
      (tester) async {
    final auth = _authWith(false, (request) {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/planning/week-menu') {
        return _json(502, {
          'code': 'CONTEXT_UNAVAILABLE',
          'message': 'De recipe-service is niet bereikbaar.',
        });
      }
      return null;
    });
    await tester.pumpWidget(_app(PlanningPage(auth: auth)));
    await tester.pumpAndSettle();

    await tester.tap(
        find.widgetWithText(FloatingActionButton, 'Genereer weekmenu'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Genereer'));
    await tester.pumpAndSettle();

    // Fout inline (ErrorBox-melding), géén voorstel in de sheet, de sheet
    // blijft open (de gebruiker kan "Opnieuw proberen" of "Sluiten").
    expect(
        find.text('De recipe-service is niet bereikbaar.'), findsOneWidget);
    expect(_sheetText('Kip met groenten'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Opnieuw proberen'),
        findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Sluiten'), findsOneWidget);
  });

  testWidgets(
      'week-afwezigheden: opgeslagen staat + wijzigen → alleen de '
      'gewijzigde dag wordt gepatcht, vóór de generate-call',
      (tester) async {
    final patched = <String>[];
    final patchBodies = <String, Object>{};
    http.BaseRequest? generateRequest;
    final auth = _authWith(false, (request) {
      final path = request.url.path;
      if (request.method == 'PATCH' &&
          path.startsWith('/planning/presence/')) {
        patched.add(path);
        final body = _bodyJson(request);
        patchBodies[path] = body['absentProfileIds'];
        return _json(200, {
          'date': path.split('/').last,
          'absent': body['absentProfileIds'],
        });
      }
      if (request.method == 'POST' && path == '/planning/week-menu') {
        generateRequest = request;
        return _json(200, _proposal());
      }
      return null;
    });
    await tester.pumpWidget(_app(PlanningPage(auth: auth)));
    await tester.pumpAndSettle();

    await tester.tap(
        find.widgetWithText(FloatingActionButton, 'Genereer weekmenu'));
    await tester.pumpAndSettle();

    // De "Afwezigheden deze week"-sectie: 7 dagen × 3 profielen = 21
    // vinkjes. Volgorde in de tree = dag (ma..zo) × profiel
    // (leden eerst: Tom, Sara; daarna kinderen: Finn).
    expect(_sheetText('Afwezigheden deze week'), findsOneWidget);
    final checks =
        tester.widgetList<Checkbox>(find.byType(Checkbox)).toList();
    expect(checks, hasLength(21));

    // De opgeslagen staat wordt getoond: Finn (c1) staat di + wo afwezig
    // → precies die twee vinkjes (index 5 en 7) zijn gecheckt.
    expect(checks.map((c) => c.value).toList(), [
      false, false, false, // ma: Tom, Sara, Finn
      false, false, true,  // di: Finn afwezig
      false, false, true,  // wo: Finn afwezig
      false, false, false, // do
      false, false, false, // vr
      false, false, false, // za
      false, false, false, // zo
    ]);

    // Nog niets gewijzigd → de "nog niet opgeslagen"-label ontbreekt.
    expect(find.text('nog niet opgeslagen'), findsNothing);

    // Sara (u2) op donderdag afwezig zetten (index 3×3+1 = 10).
    await tester.tap(find.byType(Checkbox).at(10));
    await tester.pumpAndSettle();
    expect(find.text('nog niet opgeslagen'), findsOneWidget);

    // Genereren → EERST de donderdag-PATCH (volledige vervanging met Sara),
    // daarna pas de generate-call.
    await tester.tap(find.widgetWithText(FilledButton, 'Genereer'));
    await tester.pumpAndSettle();

    expect(patched, ['/planning/presence/2026-12-24']); // alleen de
                                                        // gewijzigde dag
    expect(patchBodies['/planning/presence/2026-12-24'], ['u2']);
    expect(generateRequest, isNotNull);

    // Voorstel-fase.
    expect(_sheetText('Kip met groenten'), findsOneWidget);
  });

  // ── Weekmenu-voorstel: AI-motor ───────────────────────────────────────

  testWidgets('genereer (AI) → /ai/suggest-menu + X-Request-Id + per-dag reden',
      (tester) async {
    http.BaseRequest? aiRequest;
    http.BaseRequest? applyRequest;
    final auth = _authWith(true, (request) {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/ai/suggest-menu') {
        aiRequest = request;
        return _json(200, _proposal(withReason: true));
      }
      if (request.method == 'POST' && path == '/planning/week-menu/apply') {
        applyRequest = request;
        return _json(200, {
          'from': '2026-12-21',
          'meals': <dynamic>[],
        });
      }
      return null;
    });
    await tester.pumpWidget(_app(PlanningPage(auth: auth)));
    await tester.pumpAndSettle();

    await tester.tap(
        find.widgetWithText(FloatingActionButton, 'Genereer weekmenu'));
    await tester.pumpAndSettle();

    // De AI-kaart is zichtbaar (huishouden heeft een AI-instelling).
    expect(find.text('AI'), findsOneWidget);

    // AI-motor kiezen.
    await tester.tap(find.widgetWithText(AppCard, 'AI'));
    await tester.pumpAndSettle();

    // Genereer (AI) → POST /ai/suggest-menu met X-Request-Id.
    await tester.tap(find.widgetWithText(FilledButton, 'Genereer'));
    await tester.pumpAndSettle();

    expect(aiRequest, isNotNull);
    final requestId = aiRequest!.headers['X-Request-Id'];
    expect(requestId, isNotEmpty);
    final aiBody = _bodyJson(aiRequest!);
    expect(aiBody.containsKey('from'), isTrue);

    // Voorstel met per-dag AI-redens.
    expect(
        find.text('Tom waardeert kip het meest; veilig voor allebei.'),
        findsOneWidget);
    expect(
        find.text('Finn is jarig (afwezig); dessert als attentie.'),
        findsOneWidget);

    // Pas toe → dezelfde apply-route als de basis-motor.
    await tester.tap(find.widgetWithText(FilledButton, 'Pas toe'));
    await tester.pumpAndSettle();
    expect(applyRequest, isNotNull);
    expect(find.text('Weekmenu gepland.'), findsOneWidget);
  });

  testWidgets(
      'jarige afwezig: "Nee, skip" → dessert valt uit het weekmenu; "Ja, graag" → blijft staan',
      (tester) async {
    http.BaseRequest? applyRequest;
    final auth = _authWith(false, (request) {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/planning/week-menu') {
        return _json(200, _proposal());
      }
      if (request.method == 'POST' && path == '/planning/week-menu/apply') {
        applyRequest = request;
        return _json(200, {'from': '2026-12-21', 'meals': <dynamic>[]});
      }
      return null;
    });
    await tester.pumpWidget(_app(PlanningPage(auth: auth)));
    await tester.pumpAndSettle();

    await tester.tap(
        find.widgetWithText(FloatingActionButton, 'Genereer weekmenu'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Genereer'));
    await tester.pumpAndSettle();

    // De wo (2026-12-23): jarige Finn afwezig + voorgesteld dessert →
    // de vraag "alsnog een dessert?".
    expect(
        find.text('De jarige is die dag afwezig. Alsnog een dessert?'),
        findsOneWidget);
    // "Ja, graag" → het dessert blijft (bevestigde tekst).
    await tester.tap(find.widgetWithText(TextButton, 'Ja, graag'));
    await tester.pumpAndSettle();
    expect(find.text('Dessert blijft in het menu.'), findsOneWidget);

    // Pas toe: het wo-dessert IS mee (geen "Nee, skip" gekozen).
    await tester.tap(find.widgetWithText(FilledButton, 'Pas toe'));
    await tester.pumpAndSettle();

    final days = _bodyJson(applyRequest!)['days'] as List<dynamic>;
    final dessertEntry = days
        .cast<Map<String, dynamic>>()
        .where((e) => e['recipeId'] == 'r-dess')
        .toList();
    expect(dessertEntry, hasLength(1));
    expect(dessertEntry.single['type'], 'DESSERT');
  });

  testWidgets(
      'jarige afwezig: "Nee, skip" → dessert wordt overgeslagen uit het weekmenu',
      (tester) async {
    http.BaseRequest? applyRequest;
    final auth = _authWith(false, (request) {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/planning/week-menu') {
        return _json(200, _proposal());
      }
      if (request.method == 'POST' && path == '/planning/week-menu/apply') {
        applyRequest = request;
        return _json(200, {'from': '2026-12-21', 'meals': <dynamic>[]});
      }
      return null;
    });
    await tester.pumpWidget(_app(PlanningPage(auth: auth)));
    await tester.pumpAndSettle();

    await tester.tap(
        find.widgetWithText(FloatingActionButton, 'Genereer weekmenu'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Genereer'));
    await tester.pumpAndSettle();

    // "Nee, skip" → het dessert wordt overgeslagen.
    await tester.tap(find.widgetWithText(TextButton, 'Nee, skip'));
    await tester.pumpAndSettle();
    expect(find.text('Dessert overgeslagen.'), findsOneWidget);

    // Pas toe: het wo-dessert is er níét meer bij.
    await tester.tap(find.widgetWithText(FilledButton, 'Pas toe'));
    await tester.pumpAndSettle();

    final days = _bodyJson(applyRequest!)['days'] as List<dynamic>;
    final dessertEntry = days
        .cast<Map<String, dynamic>>()
        .where((e) => e['recipeId'] == 'r-dess')
        .toList();
    expect(dessertEntry, isEmpty);
  });

  // ── Weekmenu-voorstel: annulering (AI) ────────────────────────────────

  testWidgets(
      'annuleer (AI) tijdens genereren → cancel-call met dezelfde X-Request-Id, terug naar keuze',
      (tester) async {
    final gate = Completer<void>();
    var generateStarted = false;
    String? generateRequestId;
    String? cancelRequestId;
    var cancelCalled = false;
    final auth = _authWith(true, (request) async {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/ai/suggest-menu') {
        generateStarted = true;
        generateRequestId = request.headers['X-Request-Id'];
        await gate.future; // "LLM denkt na" — blijft lopen tot we het laten.
        return _json(200, _proposal(withReason: true));
      }
      if (request.method == 'POST' && path == '/ai/suggest-menu/cancel') {
        cancelCalled = true;
        cancelRequestId = request.headers['X-Request-Id'];
        return http.Response('', 204);
      }
      return null;
    });
    await tester.pumpWidget(_app(PlanningPage(auth: auth)));
    await tester.pumpAndSettle();

    await tester.tap(
        find.widgetWithText(FloatingActionButton, 'Genereer weekmenu'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppCard, 'AI'));
    await tester.pumpAndSettle();

    // Genereer → loading-fase met "Annuleer".
    await tester.tap(find.widgetWithText(FilledButton, 'Genereer'));
    await tester.pump();
    expect(generateStarted, isTrue);
    expect(find.widgetWithText(TextButton, 'Annuleer'), findsOneWidget);

    // "Annuleer" → de call valt + een server-side cancel-call gaat de lucht in.
    await tester.tap(find.widgetWithText(TextButton, 'Annuleer'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    // Terug in de keuzefase (géén fout, géén voorstel in de sheet).
    expect(find.text('Nieuw weekmenu'), findsOneWidget);
    expect(_sheetText('Kip met groenten'), findsNothing);
    expect(
        find.text('Het weekmenu kon niet gegenereerd worden.'), findsNothing);

    // Server-side abort: dezelfde X-Request-Id als de generate-call.
    expect(cancelCalled, isTrue);
    expect(generateRequestId, isNotNull);
    expect(cancelRequestId, generateRequestId);

    // De "LLM" draait nu nog uit: het late resultaat mag géén voorstel tonen.
    gate.complete();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_sheetText('Kip met groenten'), findsNothing);
  });
}
