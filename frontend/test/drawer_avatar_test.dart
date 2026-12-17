import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/api_config.dart';
import 'package:frontend/core/data/token_backend.dart';
import 'package:frontend/core/data/token_store.dart';
import 'package:frontend/core/widgets/app_shell.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/auth/widgets/drawer_avatar.dart';

import 'test_helpers.dart';

/// Tests voor de avatar-rij bovenaan het hamburgermenu: de groet hangt
/// af van het uur, de voornaam komt uit de sessie, en anonieme
/// schermen (geen sessie) krijgen géén avatar-rij.
http.Response _json(int status, Object body) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

/// Sessie van "Tony Lievens" — voornaam "Tony" in de groet-rij.
AuthService _auth(http.Client client) {
  final auth =
      AuthService(ApiClient(client: client, store: TokenStore(InMemoryTokenBackend())));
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

void main() {
  group('greetingFor() — groet per uur', () {
    DateTime t(int hour) => DateTime(2026, 12, 16, hour);

    test('ochtend (04:00–11:59) → Goedemorgen', () {
      expect(greetingFor(t(4)), 'Goedemorgen');
      expect(greetingFor(t(8)), 'Goedemorgen');
      expect(greetingFor(t(11)), 'Goedemorgen');
    });

    test('middag (12:00–17:59) → Goedemiddag', () {
      expect(greetingFor(t(12)), 'Goedemiddag');
      expect(greetingFor(t(15)), 'Goedemiddag');
      expect(greetingFor(t(17)), 'Goedemiddag');
    });

    test('avond (18:00–22:59) → Goedenavond', () {
      expect(greetingFor(t(18)), 'Goedenavond');
      expect(greetingFor(t(21)), 'Goedenavond');
      expect(greetingFor(t(22)), 'Goedenavond');
    });

    test('nacht (23:00–03:59) → Goedenacht', () {
      expect(greetingFor(t(23)), 'Goedenacht');
      expect(greetingFor(t(0)), 'Goedenacht');
      expect(greetingFor(t(3)), 'Goedenacht');
    });
  });

  group('drawerAvatarFor() — avatar-rij in het menu', () {
    setUp(() => ApiConfig.resetForTests());

    testWidgets('ingelogd: avatar + "Groet, Tony" + huishoudensnaam',
        (tester) async {
      final auth = _auth(MockClient((_) async => _json(404, {})));
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: AppShell(
            pageTitle: 'Testpagina',
            drawerAvatar: drawerAvatarFor(auth),
            onSettings: () {},
            onLogout: () async {},
            body: const SizedBox.expand(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await openMenu(tester);

      // Groet-rij: één van de vier groeten + voornaam "Tony".
      final greeting = find.textContaining('Tony');
      expect(greeting, findsOneWidget);
      final text = tester.widget<Text>(greeting).data!;
      expect(text,
          matches(RegExp(r'^(Goedemorgen|Goedemiddag|Goedenavond|Goedenacht), Tony$')));

      // Huishoudensnaam van de current-sessie onder de groet.
      expect(find.text('Testhuis'), findsOneWidget);
    });

    testWidgets('setup-fase (geen currentHousehold): géén huishoudensnaam',
        (tester) async {
      final auth = _auth(MockClient((_) async => _json(404, {})));
      auth.session.apply(LoginResult(
        user: const User(
          id: 'u1',
          email: 'tonyl@voorbeeld.be',
          name: 'Tony Lievens',
        ),
        // Twee huishoudens, géén current → setup-fase (huishouden kiezen).
        households: const [
          Household(
            id: 'h1',
            name: 'Testhuis',
            role: HouseholdRole.owner,
            isCurrent: false,
          ),
          Household(
            id: 'h2',
            name: 'Andershuis',
            role: HouseholdRole.member,
            isCurrent: false,
          ),
        ],
      ));
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: AppShell(
            pageTitle: 'Testpagina',
            drawerAvatar: drawerAvatarFor(auth),
            onSettings: () {},
            body: const SizedBox.expand(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await openMenu(tester);

      // Groet staat wél, huishoudensnaam niet.
      expect(find.textContaining('Tony'), findsOneWidget);
      expect(find.text('Testhuis'), findsNothing);
      expect(find.text('Andershuis'), findsNothing);
    });

    testWidgets('anoniem (geen sessie): geen avatar-rij', (tester) async {
      final auth =
          AuthService(ApiClient(client: MockClient((_) async => _json(404, {})),
              store: TokenStore(InMemoryTokenBackend())));
      expect(drawerAvatarFor(auth), isNull);

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: AppShell(
            pageTitle: 'Inloggen',
            drawerAvatar: drawerAvatarFor(auth),
            onSettings: () {},
            body: const SizedBox.expand(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await openMenu(tester);
      expect(find.byType(CircleAvatar), findsNothing);
    });
  });
}
