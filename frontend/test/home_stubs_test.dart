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
import 'package:frontend/features/shopping/pages/shopping_page.dart';
import 'package:frontend/features/settings/pages/settings_page.dart';

import 'test_helpers.dart';

/// Tests voor het dashboard-frame (home → 7 tabs): alle feature-tabs
/// (Inventaris, Recepten, Producten, Planning, Boodschappen) renderen
/// hun feature-pagina's — er zijn geen "binnenkort"-stubs meer
/// (Planning sinds v0.1.33, Boodschappen sinds v0.1.34) — de Home-tab
/// blijft het dashboard, en "Instellingen" pusht het instellingen-scherm.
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

    // De tabs zijn nu [ListTile]'s in het hamburgermenu (end-drawer):
    // open de drawer en check de items daarin.
    await openMenu(tester);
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
          find.widgetWithText(ListTile, label), findsOneWidget,
          reason: 'tab "$label" ontbreekt in het menu');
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

  testWidgets('De feature-tabs tonen hun pagina\'s (geen "binnenkort"-stubs)',
      (tester) async {
    // Planning (v0.1.33), Producten én Recepten zijn geen stubs meer
    // (eigen feature-pagina's): de mock levert voor die routes lege
    // lijsten/overzichten, voor de rest 404 (best-effort → leeg).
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
      // Inventaris (v0.1.29): lege voorraad + geen locaties → de
      // feature-pagina toont zijn leeg-state + FAB.
      if (request.method == 'GET' &&
          request.url.path == '/stock/inventory') {
        return _json(200, <dynamic>[]);
      }
      if (request.method == 'GET' &&
          request.url.path == '/stock/locations') {
        return _json(200, <dynamic>[]);
      }
      return _json(404, {});
    }));
    await tester.pumpWidget(_app(HomePage(auth: auth)));
    await tester.pumpAndSettle();

    // Boodschappen (v0.1.34): geen stub meer maar een feature-pagina
    // (gedrag gedekt in shopping_page_test.dart). De mock levert voor
    // de planning-routes 404 → de pagina toont zijn fout-staat; het
    // widget-type zelf bewijst dat het géén StubPage is.
    await tapMenuItem(tester, 'Boodschappen');
    expect(find.byType(ShoppingPage), findsOneWidget,
        reason: 'Boodschappen-tab is geen feature-pagina meer');
    expect(find.byType(StubPage), findsNothing);

    // Inventaris-tab (v0.1.29): feature-pagina — lege voorraad + FAB.
    await tapMenuItem(tester, 'Inventaris');
    expect(find.text('Nog geen voorraad.'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsOneWidget);
    // Filter-chips zijn zichtbaar.
    expect(find.widgetWithText(ChoiceChip, 'Alle'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Inname'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Verlopend'), findsOneWidget);

    // Producten-tab: de feature-pagina — lege lijst + FAB.
    await tapMenuItem(tester, 'Producten');
    expect(find.text('Nog geen producten.'), findsOneWidget);
    expect(
        find.widgetWithText(FloatingActionButton, 'Product toevoegen'),
        findsOneWidget);

    // Recepten-tab: de feature-pagina — lege gecombineerde lijst (eigen
    // + globale recepten) + FAB.
    await tapMenuItem(tester, 'Recepten');
    expect(find.text('Nog geen recepten.'), findsOneWidget);
    expect(
        find.widgetWithText(FloatingActionButton, 'Recept toevoegen'),
        findsOneWidget);

    // Terug naar Home: het dashboard-content is weer zichtbaar.
    await tapMenuItem(tester, 'Home');
    expect(find.text('Fijne dag, Tony Lievens'), findsOneWidget);
  });

  testWidgets('Instellingen pusht het instellingen-scherm', (tester) async {
    final auth = _auth(MockClient((_) async => _json(404, {})));
    await tester.pumpWidget(_app(HomePage(auth: auth)));
    await tester.pumpAndSettle();

    await tapMenuItem(tester, 'Instellingen');

    // Het instellingen-scherm staat open (gestapt boven het dashboard).
    expect(find.byType(SettingsPage), findsOneWidget);
  });
}
