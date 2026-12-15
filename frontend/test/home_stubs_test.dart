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

/// Tests voor het dashboard-frame (home → 6 tabs): de vier stub-tabs
/// renderen hun "binnenkort"-pagina, de Home-tab blijft het dashboard,
/// en "Instellingen" pusht het instellingen-scherm.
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

  testWidgets('Dashboard toont zes tabs (Home + 4 stubs + Instellingen)',
      (tester) async {
    final auth = _auth(MockClient((_) async => _json(404, {})));
    await tester.pumpWidget(_app(HomePage(auth: auth)));
    await tester.pumpAndSettle();

    for (final label in [
      'Home',
      'Inventaris',
      'Recepten',
      'Producten',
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
    final auth = _auth(MockClient((_) async => _json(404, {})));
    await tester.pumpWidget(_app(HomePage(auth: auth)));
    await tester.pumpAndSettle();

    // (tab-label, stub-titel, stub-subtitle) — de titel staat óók in de
    // balk, dus zoeken binnen de [StubPage] zelf.
    const tabs = [
      ('Inventaris', 'Inventaris', 'Kortingslijst & voorraad op één plek — binnenkort in de app.'),
      ('Recepten', 'Recepten', 'Recepten en suggesties op basis van je voorraad — binnenkort in de app.'),
      ('Producten', 'Producten', 'Je productcatalogus, eigen en global — binnenkort in de app.'),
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
