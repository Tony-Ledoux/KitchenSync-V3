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
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/home/pages/home_page.dart';
import 'package:frontend/features/home/widgets/stub_page.dart';
import 'package:frontend/features/settings/pages/settings_page.dart';

/// Tests voor het dashboard-frame (home → 7 tabs): de stub-tabs
/// (Inventaris, Planning, Boodschappen) renderen hun "binnenkort"-pagina,
/// Recepten/Producten hun feature-pagina's, de Home-tab blijft het
/// dashboard, en "Instellingen" pusht het instellingen-scherm.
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

/// Sessie met één **actief** huishouden — [HomeContent] toont dan het
/// welkomstblok (geen keuzelijst).
AuthService _auth(http.Client client) {
  final auth = AuthService(ApiClient(client: client, store: TokenStore(InMemoryTokenBackend())));
  auth.session.apply(LoginResult(
    user: _me(),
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

  testWidgets('Dashboard toont zeven tabs (Home + 5 pagina\'s + Instellingen)',
      (tester) async {
    final auth = _auth(MockClient((_) async => _json(404, {})));
    await tester.pumpWidget(_app(HomePage(auth: auth)));
    await tester.pumpAndSettle();

    for (final label in [
      'Home',
      'Inventaris',
      'Recepten',
      'Producten',
      'Planning',
      'Boodschappen',
      'Instellingen',
    ]) {
      expect(
          find.widgetWithText(NavigationDestination, label), findsOneWidget,
          reason: 'tab "$label" ontbreekt in de balk');
    }
  });

  testWidgets('Home-tab (default) toont het dashboard-content',
      (tester) async {
    final auth = _auth(MockClient((_) async => _json(404, {})));
    await tester.pumpWidget(_app(HomePage(auth: auth)));
    await tester.pumpAndSettle();

    expect(find.text('Fijne dag, Tony Lievens'), findsOneWidget);
    expect(find.text('Testhuis'), findsOneWidget);
  });

  testWidgets('Elke stub-tab toont zijn "binnenkort"-pagina', (tester) async {
    // Producten én Recepten zijn geen stubs meer (eigen feature-pagina's):
    // de mock levert voor die routes lege lijsten, voor de rest 404
    // (best-effort masterlists → leeg).
    final auth = _auth(MockClient((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/recipes/products') {
        return _json(200, {
          'content': <dynamic>[],
          'totalElements': 0,
          'totalPages': 0,
          'page': 0,
          'size': 100,
        });
      }
      if (request.method == 'GET' && request.url.path == '/recipes') {
        return _json(200, {
          'content': <dynamic>[],
          'totalElements': 0,
          'totalPages': 0,
          'page': 0,
          'size': 100,
        });
      }
      if (request.method == 'GET' &&
          request.url.path == '/recipes/catalog') {
        return _json(200, {
          'content': <dynamic>[],
          'totalElements': 0,
          'totalPages': 0,
          'page': 0,
          'size': 100,
        });
      }
      return _json(404, {});
    }));
    await tester.pumpWidget(_app(HomePage(auth: auth)));
    await tester.pumpAndSettle();

    // (tab-label, stub-titel, stub-subtitle) — de titel staat óók in de
    // balk, dus zoeken binnen de [StubPage] zelf.
    const tabs = [
      ('Inventaris', 'Inventaris', 'Kortingslijst & voorraad op één plek — binnenkort in de app.'),
      ('Planning', 'Planning', 'Maaltijden per dag plannen op basis van je recepten en voorraad — binnenkort in de app.'),
      ('Boodschappen', 'Boodschappen', 'Samengestelde boodschappenlijst op basis van je voorraad — binnenkort in de app.'),
    ];
    for (final (tab, title, subtitle) in tabs) {
      await tester.tap(find.widgetWithText(NavigationDestination, tab));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(StubPage, title), findsOneWidget,
          reason: 'stub "$tab" toont niet zijn titel');
      expect(find.text(subtitle), findsOneWidget,
          reason: 'stub "$tab" toont niet zijn uitleg');
    }

    // Producten-tab: de feature-pagina — lege lijst + FAB.
    await tester.tap(find.widgetWithText(NavigationDestination, 'Producten'));
    await tester.pumpAndSettle();
    expect(find.text('Nog geen eigen producten.'), findsOneWidget);
    expect(
        find.widgetWithText(FloatingActionButton, 'Product toevoegen'),
        findsOneWidget);

    // Recepten-tab: de feature-pagina — lege lijst + FAB + de segmenten
    // "Mijn recepten"/"Catalogus" (deze test draait op het eerste segment).
    await tester.tap(find.widgetWithText(NavigationDestination, 'Recepten'));
    await tester.pumpAndSettle();
    expect(find.text('Mijn recepten'), findsOneWidget);
    expect(find.text('Catalogus'), findsWidgets); // segment én eventueel leeg-state
    expect(find.text('Nog geen recepten.'), findsOneWidget);
    expect(
        find.widgetWithText(FloatingActionButton, 'Recept toevoegen'),
        findsOneWidget);

    // Terug naar Home: het dashboard-content is weer zichtbaar.
    await tester.tap(find.widgetWithText(NavigationDestination, 'Home'));
    await tester.pumpAndSettle();
    expect(find.text('Fijne dag, Tony Lievens'), findsOneWidget);
  });

  testWidgets('Instellingen pusht het instellingen-scherm', (tester) async {
    final auth = _auth(MockClient((_) async => _json(404, {})));
    await tester.pumpWidget(_app(HomePage(auth: auth)));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(NavigationDestination, 'Instellingen'));
    await tester.pumpAndSettle();

    // Het instellingen-scherm staat open (gestapt boven het dashboard).
    expect(find.byType(SettingsPage), findsOneWidget);
  });
}
