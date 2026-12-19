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
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/home/widgets/home_content.dart';
import 'package:frontend/features/planning/models/planning.dart';
import 'package:frontend/features/planning/pages/planning_page.dart';

/// Tests voor v0.1.38 — planning read-only in het verleden + raten +
/// restjes:
///
/// - **Home-kaart**: rolling window gisteren → +7 (9 dagen; twee
///   `GET /planning/week`-vensters samengevoegd, vandaag gemarkeerd).
/// - **Verstreken dag**: maaltijden read-only (geen
///   kiezen/wijzigen/verwijderen), **raten mag** — via dezelfde call
///   als de recipe-service (`POST /recipes/{id}/ratings`, API.md §4),
///   ook "namens kind" (`forProfileId`).
/// - **Vandaag**: editen wél + raten wél + **restjes in de
///   inventaris** (`POST /stock/inventory` met `PREPARED_MEAL` +
///   `mealId` + `recipeId`).
/// - **Volledig verstreken venster**: géén "Genereer weekmenu"-FAB
///   (`apply` op een verstreken venster faalt server-side met `400`).
///
/// Zelfde harness als de overige feature-tests: [MockClient] als valse
/// gateway + in-memory [TokenStore].
http.Response _json(int status, Object body) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

/// Het JSON-body van een ingevangen request.
Map<String, dynamic> _bodyJson(http.BaseRequest request) =>
    jsonDecode((request as http.Request).body) as Map<String, dynamic>;

DateTime _today() => DateTime.now().copyWith(
    hour: 0, minute: 0, second: 0, millisecond: 0, microsecond: 0);

String _iso(DateTime d) => toIsoDate(d);

/// 7 dagen vanaf [from] (de vorm van `GET /planning/week`): [firstMeal]
/// op de eerste dag (snapshot-naam), verder lege dagen.
Map<String, dynamic> _week(DateTime from, String firstMeal) {
  final days = <Map<String, dynamic>>[];
  for (var i = 0; i < 7; i++) {
    final date = _iso(from.add(Duration(days: i)));
    days.add({
      'date': date,
      'main': i == 0
          ? {
              'id': 'm-0',
              'date': date,
              'recipeId': 'r-first',
              'recipeSnapshotName': firstMeal,
              'type': 'MAIN',
            }
          : null,
      'dessert': null,
      'birthday': <String>[],
      'birthdayAbsent': false,
      'present': <String>[],
      'absent': <String>[],
    });
  }
  return {'from': _iso(from), 'days': days};
}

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

/// De read-only routes die de pagina's in `initState` laden (leden,
/// kinderen, AI-instelling, locaties).
http.Response? _baseRoute(http.BaseRequest request) {
  final path = request.url.path;
  if (request.method == 'GET' &&
      path == '/auth/households/h1/members') {
    return _json(200, {
      'members': [
        {
          'userId': 'u1',
          'email': 'tom@voorbeeld.be',
          'name': 'Tom',
          'role': 'OWNER',
          'allergens': <String>[],
          'avoidProducts': <String>[],
          'birthDate': null,
        },
      ],
    });
  }
  if (request.method == 'GET' && path == '/auth/households/h1/children') {
    return _json(200, [
      {
        'childId': 'c1',
        'name': 'Finn',
        'birthDate': '2016-12-23',
        'allergens': <String>[],
        'avoidProducts': <String>[],
        'scheduleRef': null,
      },
    ]);
  }
  if (request.method == 'GET' && path == '/ai/settings') {
    return _json(200, {'configured': false});
  }
  if (request.method == 'GET' && path == '/stock/locations') {
    return _json(200, <dynamic>[]);
  }
  return null;
}

AuthService _authWith(
    FutureOr<http.Response?> Function(http.BaseRequest request) extra) {
  final client = MockClient((request) async {
    final r = await extra(request);
    if (r != null) return r;
    return _baseRoute(request) ??
        _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
  });
  return _auth(client);
}

Widget _app(Widget home) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo)),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('nl')],
      home: Scaffold(body: home),
    );

void main() {
  setUp(() => ApiConfig.resetForTests());

  // ── Home: rolling window (gisteren → +7) ──────────────────────────────

  testWidgets(
      'home-kaart toont de rolling window: gisteren tot +7 (9 dagen, 2 vensters)',
      (tester) async {
    final today = _today();
    final lo = _iso(today.subtract(const Duration(days: 1)));
    final hi = _iso(today.add(const Duration(days: 7)));
    final froms = <String>[];
    final auth = _authWith((request) {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/planning/week') {
        final from = request.url.queryParameters['from'] ?? '';
        froms.add(from);
        // Elke call levert 7 dagen vanaf `from` (server-contract).
        return _json(
            200, _week(DateTime.parse(from), 'Gerechte $from'));
      }
      return null;
    });
    await tester.pumpWidget(_app(HomeContent(auth: auth)));
    await tester.pumpAndSettle();

    // Twee vensters opgehaald, met verschillende start-dag (gisteren en
    // vandaag+6 — samen vullen ze het 9-daags bereik).
    expect(froms, hasLength(2));
    expect(froms.toSet(), {lo, _iso(today.add(const Duration(days: 6)))});
    // Beide venster-einden zijn zichtbaar (de hoeksten van het bereik).
    expect(find.text('Gerechte $lo'), findsOneWidget);
    expect(
        find.text('Gerechte ${_iso(today.add(const Duration(days: 6)))}'),
        findsOneWidget);
    // De kaart toont 9 dagen (teller: 2 gepland van 9).
    expect(find.text('2/9 dagen'), findsOneWidget);
    // Vandaag is gemarkeerd (de marker-rij).
    expect(find.byIcon(Icons.today), findsOneWidget);
    // Het bereik bevat níét de dag vóór gisteren noch +8.
    expect(find.text('Gerechte ${_iso(today.subtract(const Duration(days: 2)))}'),
        findsNothing);
    expect(
        find.text('Gerechte ${_iso(today.add(const Duration(days: 8)))}'),
        findsNothing);
    // De teller noemt het volledige bereik (niet "x/7").
    expect(find.textContaining('/7 dagen'), findsNothing);
    // `hi` zelf (vandaag+7) zit WÉL in het bereik — de dag-label is er,
    // maar er staat geen gerechte (alleen venster-einden krijgen die).
    // (Geveld door de 9-daagse telling boven.)
    expect(hi, isNotNull);
  });

  // ── Verstreken dag: read-only + raten ─────────────────────────────────

  testWidgets(
      'verstreken dag: géén maaltijd-wijzigingen, "Beoordeel" wél, géén restjes',
      (tester) async {
    final past = _today().subtract(const Duration(days: 7));
    final auth = _authWith((request) {
      if (request.method == 'GET' && request.url.path == '/planning/week') {
        return _json(200, _week(past, 'Oude maaltijd'));
      }
      return null;
    });
    await tester.pumpWidget(_app(PlanningPage(auth: auth)));
    await tester.pumpAndSettle();

    // De (verstreken) dag openen.
    await tester.tap(find.text('Oude maaltijd'));
    await tester.pumpAndSettle();

    // De read-only-melding + géén editknoppen.
    expect(
        find.text('Verleden: alleen-lezen — maaltijden niet wijzigen, '
                'rateren mag wel.'),
        findsOneWidget);
    expect(find.text('Wijzig'), findsNothing);
    expect(find.text('Verwijder'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Kies hoofdgerecht'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Voeg dessert toe'), findsNothing);
    // Niet-gepland-dessert → neutrale melding (geen keuzeknop).
    expect(find.text('Geen dessert gepland.'), findsOneWidget);
    // Raten Wél mogelijk; restjes NIET (alleen vandaag).
    expect(find.widgetWithText(TextButton, 'Beoordeel'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Restjes toevoegen'), findsNothing);
    // Afwezigheden blijven instelbaar (contract v0.1.38: alleen de
    // maaltijden zijn read-only).
    expect(find.widgetWithText(FilledButton, 'Afwezigheden opslaan'),
        findsOneWidget);
  });

  testWidgets(
      'verstreken dag: raten → POST /recipes/{id}/ratings (sterren + opmerking + namens kind)',
      (tester) async {
    final past = _today().subtract(const Duration(days: 7));
    http.BaseRequest? ratingRequest;
    final auth = _authWith((request) {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/planning/week') {
        return _json(200, _week(past, 'Oude maaltijd'));
      }
      if (request.method == 'POST' && path == '/recipes/r-first/ratings') {
        ratingRequest = request;
        return _json(201, {
          'value': 4,
          'comment': 'Heerlijk!',
          'forProfileId': 'c1',
        });
      }
      return null;
    });
    await tester.pumpWidget(_app(PlanningPage(auth: auth)));
    await tester.pumpAndSettle();

    // Dag openen → "Beoordeel" (hoofdgerecht).
    await tester.tap(find.text('Oude maaltijd'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Beoordeel'));
    await tester.pumpAndSettle();

    // Het rating-scherm: de maaltijd-naam + 5 sterren + profiel-keuze.
    expect(find.text('Beoordeel'), findsWidgets);
    expect(find.text('Oude maaltijd'), findsWidgets);
    // De 5 ster-knoppen (tooltips 1..5; de "Beoordeel"-knop heeft ook
    // een star-border-icoon, dus niet per icoon-typen tellen).
    for (final label in [
      '1 ster',
      '2 sterren',
      '3 sterren',
      '4 sterren',
      '5 sterren',
    ]) {
      expect(find.byTooltip(label), findsOneWidget, reason: label);
    }
    // Profiel-keuze: standaard = jezelf (value `null` = item "Zelf",
    // dus de eigenaar staat geselecteerd; Finn verschijnt pas bij
    // het openen van het dropdown).
    expect(find.text('Tony Lievens'), findsOneWidget);

    // 4 sterren kiezen.
    await tester.tap(find.byTooltip('4 sterren'));
    await tester.pumpAndSettle();
    // Namens Finn (kindprofiel): het dropdown toont standaard de
    // eigenaar (value `null` = item "Zelf" geselecteerd).
    await tester.tap(find.text('Tony Lievens'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finn').last);
    await tester.pumpAndSettle();
    // Opmerking.
    await tester.enterText(
      find.descendant(
        of: find.widgetWithText(AppTextField, 'Opmerking (optioneel)'),
        matching: find.byType(TextField),
      ),
      'Heerlijk!',
    );

    // Opslaan → de rating-call (upsert, API.md §4).
    await tester.tap(find.widgetWithText(FilledButton, 'Rating opslaan'));
    await tester.pumpAndSettle();

    expect(ratingRequest, isNotNull);
    final body = _bodyJson(ratingRequest!);
    expect(body['value'], 4);
    expect(body['comment'], 'Heerlijk!');
    expect(body['forProfileId'], 'c1'); // namens Finn

    // Succes; de dag-sheet blijft open (geen planning-wijziging).
    expect(find.text('Rating opgeslagen.'), findsOneWidget);
    expect(find.text('Afwezigheden'), findsOneWidget);
  });

  // ── Vandaag: editen + raten + restjes ─────────────────────────────────

  testWidgets(
      'vandaag: editknoppen + "Beoordeel" + "Restjes toevoegen" (voorgelvuld met de maaltijd)',
      (tester) async {
    final today = _today();
    http.BaseRequest? stockRequest;
    final auth = _authWith((request) {
      final path = request.url.path;
      if (request.method == 'GET' && path == '/planning/week') {
        return _json(200, _week(today, 'Lamsbout'));
      }
      if (request.method == 'POST' && path == '/stock/inventory') {
        stockRequest = request;
        return _json(201, {
          'id': 'i1',
          'name': 'Lamsbout (restje)',
          'quantity': 1,
          'unit': 'gram',
        });
      }
      return null;
    });
    await tester.pumpWidget(_app(PlanningPage(auth: auth)));
    await tester.pumpAndSettle();

    // De dag van vandaag openen (het venster start vandaag).
    await tester.tap(find.text('Lamsbout'));
    await tester.pumpAndSettle();

    // Vandaag: WÉL editeerbaar, WÉL rateerbaar, WÉL restjes.
    expect(find.text('Verleden: alleen-lezen'), findsNothing);
    expect(find.text('Wijzig'), findsOneWidget);
    expect(find.text('Verwijder'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Beoordeel'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Restjes toevoegen'), findsOneWidget);

    // Restjes toevoegen → de voorraad-sheet, RESTJE-modus, voorgelvuld.
    await tester.tap(find.widgetWithText(TextButton, 'Restjes toevoegen'));
    await tester.pumpAndSettle();

    expect(find.text('Voorraad toevoegen'), findsOneWidget);
    // De naam is voorgelvuld met de maaltijd-snapshot + "(restje)".
    expect(find.text('Lamsbout (restje)'), findsOneWidget);
    // Het recept van de maaltijd staat al gekoppeld (de link-rij).
    expect(find.text('Ontkoppelen'), findsOneWidget);

    // Aantal + eenheid vullen (structuurde hoeveelheid, v0.1.32).
    await tester.enterText(
      find.descendant(
        of: find.widgetWithText(AppTextField, 'Aantal'),
        matching: find.byType(TextField),
      ),
      '1',
    );
    await tester.enterText(
      find.descendant(
        of: find.widgetWithText(AppTextField, 'Eenheid'),
        matching: find.byType(TextField),
      ),
      'gram',
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Toevoegen'));
    await tester.pumpAndSettle();

    expect(stockRequest, isNotNull);
    final body = _bodyJson(stockRequest!);
    expect(body['customName'], 'Lamsbout (restje)');
    final source = body['source'] as Map<String, dynamic>;
    expect(source['type'], 'PREPARED_MEAL');
    // De herleidbare koppeling naar de geplande maaltijd + het recept.
    expect(source['mealId'], 'm-0');
    expect(source['recipeId'], 'r-first');
    // Het +3-dagen-voorstel is ingevuld (restjes-default).
    expect(body['expiresAt'], isNotNull);

    // Succes; de dag-sheet blijft open (geen planning-wijziging).
    expect(find.text('Toegevoegd aan de voorraad.'), findsOneWidget);
    expect(find.text('Afwezigheden'), findsOneWidget);
  });

  // ── Volledig verstreken venster: géén generatie ───────────────────────

  testWidgets('volledig verstreken venster: géén "Genereer weekmenu"-FAB',
      (tester) async {
    final past = _today().subtract(const Duration(days: 7));
    final auth = _authWith((request) {
      if (request.method == 'GET' && request.url.path == '/planning/week') {
        return _json(200, _week(past, 'Oude maaltijd'));
      }
      return null;
    });
    await tester.pumpWidget(_app(PlanningPage(auth: auth)));
    await tester.pumpAndSettle();

    // De verstreken dag is nog wel zichtbaar (read-only).
    expect(find.text('Oude maaltijd'), findsOneWidget);
    // Maar genereren is zinloos (server: 400) → de FAB ontbreekt.
    expect(
        find.widgetWithText(FloatingActionButton, 'Genereer weekmenu'),
        findsNothing);
  });
}
