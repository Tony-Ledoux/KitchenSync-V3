import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/api_config.dart';
import 'package:frontend/core/data/app_theme.dart';
import 'package:frontend/core/data/onboarding_prefs.dart';
import 'package:frontend/core/data/token_backend.dart';
import 'package:frontend/core/data/token_store.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/auth/data/reset_link.dart';
import 'package:frontend/features/auth/pages/login_page.dart';
import 'package:frontend/features/auth/pages/reset_password_page.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/auth/widgets/forgot_password_dialog.dart';
import 'package:frontend/features/settings/pages/settings_page.dart';
import 'package:frontend/features/settings/widgets/url_dialog.dart';
import 'package:frontend/app.dart';

import 'test_helpers.dart';

/// Test-helpers: een [MockClient] als valse gateway + een in-memory
/// [TokenStore], zodat de volledige flow (login → setup → app → logout)
/// zonder netwerk te testen is.
http.Response _json(int status, Object body) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

Map<String, dynamic> _userJson() {
  return {
    'id': 'u1',
    'email': 'tonyl@voorbeeld.be',
    'name': 'Tony Lievens',
    'avatarRef': null,
    'allergens': <Map<String, dynamic>>[],
  };
}

Map<String, dynamic> _householdEntry(
  String id,
  String name, {
  bool current = false,
  String role = 'OWNER',
}) {
  return {
    'householdId': id,
    'name': name,
    'role': role,
    'isCurrent': current,
  };
}

Map<String, dynamic> _loginPayload(List<Map<String, dynamic>> households) {
  return {
    'accessToken': 'access-1',
    'refreshToken': 'refresh-1',
    'user': _userJson(),
    'households': households,
  };
}

/// Bouwt een [AuthService] rond [client] (de "gateway" in de test).
AuthService _buildAuth(http.Client client, TokenStore store) =>
    AuthService(ApiClient(client: client, store: store));

TokenStore _freshStore() => TokenStore(InMemoryTokenBackend());

/// De scrollbare lijst van de instellingen-pagina (gestapt boven het
/// dashboard). Zonder expliciete `scrollable:` zou [WidgetController
/// .scrollUntilVisible] de EERSTE `Scrollable` in de boom rollen — die is
/// het dashboard eronder, waardoor de instellingenlijst nooit verschuift
/// en een lazy-tile ("Nieuw huishouden aanmaken") nooit opbouwt.
Finder _settingsScrollable() => find
    .descendant(of: find.byType(SettingsPage), matching: find.byType(Scrollable))
    .first;

/// Het e-mailveld in de reset-dialoog (het loginscherm heeft ook een
/// AppTextField met label "E-mail" — dus zoeken binnen de dialoog).
/// De dialoog is een bottom sheet (niet meer een AlertDialog), dus zoeken
/// binnen [ForgotPasswordDialog].
Finder _dialogEmailField() => find.descendant(
      of: find.byType(ForgotPasswordDialog),
      matching: find.byType(TextField),
    );

void main() {
  setUp(() {
    // Nieuw async-API: in-memory store als platformimplementatie (geen
    // method channel in de tests), net als `setMockInitialValues` destijds.
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    ApiConfig.resetForTests();
    AppTheme.resetForTests();
    // Deze suite test de bestaande-user-flow (login → dashboard/instellingen),
    // dus de onboarding-flow (v0.1.36) moet deze accounts als voltooid zien.
    OnboardingPrefs.setCompleteAllForTests(true);
  });

  tearDown(() {
    SharedPreferencesAsyncPlatform.instance = null;
    AppTheme.resetForTests();
    OnboardingPrefs.setCompleteAllForTests(false);
  });

  testWidgets('Login-scherm toont e-mail + wachtwoordveld', (tester) async {
    final auth = _buildAuth(MockClient((_) async => _json(404, {})), _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    expect(find.text('Welkom terug'), findsOneWidget);
    expect(find.text('E-mail'), findsOneWidget);
    expect(find.text('Wachtwoord'), findsOneWidget);
    expect(find.text('Nog geen account?'), findsOneWidget);
  });

  testWidgets('Lege submit toont validatiefouten', (tester) async {
    final auth = _buildAuth(MockClient((_) async => _json(404, {})), _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
    await tester.pump();

    expect(find.text('E-mail is verplicht.'), findsOneWidget);
    expect(find.text('Wachtwoord is verplicht.'), findsOneWidget);
  });

  testWidgets('Registratiemodus toont herhaal-veld', (tester) async {
    final auth = _buildAuth(MockClient((_) async => _json(404, {})), _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tester.ensureVisible(find.widgetWithText(TextButton, 'Registreren'));
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, 'Registreren'));
    await tester.pump();

    expect(find.text('Maak een account'), findsOneWidget);
    expect(find.text('Herhaal wachtwoord'), findsOneWidget);
    expect(find.text('Al een account?'), findsOneWidget);
  });

  testWidgets(
      'Eén huishouden: login → dashboard → uitloggen (via API)',
      (tester) async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      final path = request.url.path;
      if (request.method == 'POST' && path == '/auth/login') {
        return _json(200, _loginPayload([
          _householdEntry('h1', 'Het huishouden van Tony', current: true),
        ]));
      }
      if (request.method == 'POST' && path == '/auth/logout') {
        return http.Response('', 204);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _buildAuth(client, _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
    await tester.enterText(find.byType(TextField).at(1), 'wachtwoord123');
    await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
    await tester.pumpAndSettle();

    // Dashboard (v0.1.17) met de echte user + actieve huishoudenskaart.
    expect(find.text('Fijne dag, Tony Lievens'), findsOneWidget);
    expect(find.text('Het huishouden van Tony'), findsOneWidget);
    // (v0.1.29) het dashboard doet na het login nog voorraad-calls
    // (spoedig-verlopend + Inname-teller) → de login is de EERSTE call.
    expect(calls.first, 'POST /auth/login');

    // Instellingen openen via de balk onderaan het dashboard.
    await tapMenuItem(tester, 'Instellingen');
    expect(find.text('Tony Lievens'), findsOneWidget);

    // Uitloggen via bevestigingsdialog (tile ligt onderin de lazy ListView).
    await tester.scrollUntilVisible(
        find.text('Uitloggen'), 200,
        scrollable: _settingsScrollable());
    await tester.pumpAndSettle(); // ensureVisible-toepassen vóór de tap
    await tester.tap(find.widgetWithText(InkWell, 'Uitloggen'));
    await tester.pumpAndSettle();
    expect(find.text('Uitloggen?'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Uitloggen'));
    await tester.pumpAndSettle();

    // POST /auth/logout is verstuurd én terug op het login-scherm.
    expect(calls, contains('POST /auth/logout'));
    expect(find.text('Welkom terug'), findsOneWidget);
    // Groene succes-snackbar (blijft over het nieuwe scherm heen zichtbaar).
    expect(find.text('Succesvol afgemeld.'), findsOneWidget);
  });

  testWidgets(
      'Uitloggen via het hamburgermenu: bevestigen → uitgelogd',
      (tester) async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      final path = request.url.path;
      if (request.method == 'POST' && path == '/auth/login') {
        return _json(200, _loginPayload([
          _householdEntry('h1', 'Het huishouden van Tony', current: true),
        ]));
      }
      if (request.method == 'POST' && path == '/auth/logout') {
        return http.Response('', 204);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _buildAuth(client, _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
    await tester.enterText(find.byType(TextField).at(1), 'wachtwoord123');
    await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
    await tester.pumpAndSettle();
    expect(find.text('Fijne dag, Tony Lievens'), findsOneWidget);

    // "Uitloggen" is het laatste item in het hamburgermenu (end-drawer).
    await openMenu(tester);
    await tester.tap(find.widgetWithText(ListTile, 'Uitloggen'));
    await tester.pumpAndSettle();

    // Bevestigingsdialoog vóór de call (de drawer is al gesloten).
    expect(find.text('Uitloggen?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Uitloggen'));
    await tester.pumpAndSettle();

    // POST /auth/logout verstuurd én terug op het login-scherm.
    expect(calls, contains('POST /auth/logout'));
    expect(find.text('Welkom terug'), findsOneWidget);
    expect(find.text('Succesvol afgemeld.'), findsOneWidget);
  });

  testWidgets(
      'Uitloggen via het hamburgermenu: annuleren → nog ingelogd',
      (tester) async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      final path = request.url.path;
      if (request.method == 'POST' && path == '/auth/login') {
        return _json(200, _loginPayload([
          _householdEntry('h1', 'Het huishouden van Tony', current: true),
        ]));
      }
      if (request.method == 'POST' && path == '/auth/logout') {
        return http.Response('', 204);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _buildAuth(client, _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
    await tester.enterText(find.byType(TextField).at(1), 'wachtwoord123');
    await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
    await tester.pumpAndSettle();
    expect(find.text('Fijne dag, Tony Lievens'), findsOneWidget);

    await openMenu(tester);
    await tester.tap(find.widgetWithText(ListTile, 'Uitloggen'));
    await tester.pumpAndSettle();
    expect(find.text('Uitloggen?'), findsOneWidget);

    // Annuleren: géén logout-call, nog steeds op het dashboard.
    await tester.tap(find.widgetWithText(TextButton, 'Annuleren'));
    await tester.pumpAndSettle();
    expect(calls, isNot(contains('POST /auth/logout')));
    expect(find.text('Fijne dag, Tony Lievens'), findsOneWidget);
  });

  testWidgets(
      'Geen huishoudens: login → direct instellingen → aanmaken',
      (tester) async {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/auth/login') {
        return _json(200, _loginPayload(<Map<String, dynamic>>[]));
      }
      if (request.method == 'POST' && path == '/auth/households') {
        return _json(200, _loginPayload([
          _householdEntry('h9', 'Testhuis', current: true),
        ]));
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _buildAuth(client, _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
    await tester.enterText(find.byType(TextField).at(1), 'wachtwoord123');
    await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
    await tester.pumpAndSettle();

    // 0 huishoudens → direct het instellingen-scherm (niet het dashboard):
    // daar zitten "Nieuw huishouden aanmaken" + "Ik heb een uitnodiging".
    expect(find.byType(SettingsPage), findsOneWidget);

    // "Nieuw huishouden aanmaken" → dialoog → naam → Aanmaken →
    // login-payload: het nieuwe huishouden is direct actief.
    await tester.scrollUntilVisible(
        find.text('Nieuw huishouden aanmaken'), 200,
        scrollable: _settingsScrollable());
    await tester.tap(find.widgetWithText(InkWell, 'Nieuw huishouden aanmaken'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(AppTextField, 'Naam van het huishouden'), 'Testhuis');
    await tester.tap(find.widgetWithText(FilledButton, 'Aanmaken'));
    await tester.pumpAndSettle();

    // Sessie aangevuld (0→1 huishoudens): de root schakelt van het
    // instellingen-scherm terug naar het dashboard met de actieve kaart.
    expect(auth.session.currentHousehold?.id, 'h9');
    await tester.pumpAndSettle();
    expect(find.text('Testhuis'), findsOneWidget);
    expect(find.text('Jouw rol: Eigenaar'), findsOneWidget);
  });

  testWidgets(
      'Meerdere huishoudens: login → eenmalige keuze → actieve kaart',
      (tester) async {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/auth/login') {
        return _json(200, _loginPayload([
          _householdEntry('hA', 'Huis A'),
          _householdEntry('hB', 'Huis B'),
        ]));
      }
      if (request.method == 'POST' && path == '/auth/switch') {
        // Het body moet het gekozen huishouden bevatten.
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['householdId'] != 'hB') {
          return _json(404,
              {'code': 'NOT_FOUND', 'message': 'Huishouden niet gevonden.'});
        }
        return _json(200, _loginPayload([
          _householdEntry('hA', 'Huis A'),
          _householdEntry('hB', 'Huis B', current: true),
        ]));
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _buildAuth(client, _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
    await tester.enterText(find.byType(TextField).at(1), 'wachtwoord123');
    await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
    await tester.pumpAndSettle();

    // Dashboard (2+ huishoudens, nog geen actief): eenmalige keuze.
    expect(find.text('Kies een huishouden'), findsOneWidget);
    expect(find.text('Huis A'), findsOneWidget);
    expect(find.text('Huis B'), findsOneWidget);

    // Huis B kiezen → switch-call → actieve kaart op het dashboard.
    await tester.tap(find.widgetWithText(ListTile, 'Huis B'));
    await tester.pumpAndSettle();

    // De keuzelijst is weg; de actieve kaart toont huishouden + rol.
    expect(find.text('Kies een huishouden'), findsNothing);
    expect(find.text('Fijne dag, Tony Lievens'), findsOneWidget);
    expect(find.text('Huis B'), findsOneWidget);
    expect(find.text('Jouw rol: Eigenaar'), findsOneWidget);
  });

  testWidgets(
      'Nieuw huishouden (settings): aanmaken → POST /auth/households → '
      'nieuw huishouden is actief', (tester) async {
    var createCalls = 0;
    Map<String, dynamic>? seenBody;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/auth/login') {
        return _json(200, _loginPayload([
          _householdEntry('h1', 'Huis A', current: true),
        ]));
      }
      if (request.method == 'POST' && path == '/auth/households') {
        createCalls++;
        seenBody = jsonDecode(request.body) as Map<String, dynamic>;
        // Login-payload: het nieuwe huishouden is direct actief.
        return _json(200, _loginPayload([
          _householdEntry('h1', 'Huis A'),
          _householdEntry('h9', 'Huis B', current: true),
        ]));
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _buildAuth(client, _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    // Inloggen.
    await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
    await tester.enterText(find.byType(TextField).at(1), 'wachtwoord123');
    await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
    await tester.pumpAndSettle();

    // Instellingen openen via de balk onderaan het dashboard (v0.1.17).
    await tapMenuItem(tester, 'Instellingen');

    // Huishoudens-boom: het actieve huishouden staat uitgeklapt met
    // de huishoudensspecifieke tiles; inactieve huishoudens dichtgeklapt.
    await tester.scrollUntilVisible(
        find.text('Kindprofielen'), 300,
        scrollable: _settingsScrollable());
    expect(find.text('Kindprofielen'), findsOneWidget);
    expect(find.text('Uitnodigingen'), findsOneWidget);
    expect(find.text('Opslaglocaties'), findsOneWidget);
    await tester.scrollUntilVisible(
        find.text('Nieuw huishouden aanmaken'), 300,
        scrollable: _settingsScrollable());
    await tester.ensureVisible(find.text('Nieuw huishouden aanmaken'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(InkWell, 'Nieuw huishouden aanmaken'));
    await tester.pumpAndSettle();
    expect(find.text('Nieuw huishouden aanmaken'), findsWidgets);

    // Naam invullen + aanmaken.
    await tester.enterText(
        find.widgetWithText(AppTextField, 'Naam van het huishouden'), 'Huis B');
    await tester.tap(find.widgetWithText(FilledButton, 'Aanmaken'));
    await tester.pumpAndSettle();

    // Call verstuurd met de naam; het nieuwe huishouden is nu actief
    // (sessie aangevuld uit het login-payload) + succes-snackbar.
    expect(createCalls, 1);
    expect(seenBody, {'name': 'Huis B'});
    expect(find.text('Huishouden "Huis B" aangemaakt — je bent er nu OWNER van.'),
        findsOneWidget);
    await tester.scrollUntilVisible(
        find.text('Kindprofielen'), 300,
        scrollable: _settingsScrollable());
    // Huis A is nu inactief (dichtgeklapt → géén sub-items); Huis B is
    // actief → de sub-items staan precies één keer, onder Huis B.
    expect(find.text('Kindprofielen'), findsOneWidget);
    expect(find.text('Uitnodigingen'), findsOneWidget);
    expect(find.text('Opslaglocaties'), findsOneWidget);
    // Boom-UI: de actieve rij (Huis B) toont 'Jouw rol: Eigenaar · actief'.
    await tester.scrollUntilVisible(find.text('Jouw rol: Eigenaar · actief'), 300);
    expect(find.text('Jouw rol: Eigenaar · actief'), findsOneWidget);
  });

  testWidgets(
      'Nieuw huishouden (settings): lege naam → validatiefout, géén API-call',
      (tester) async {
    var createCalls = 0;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/auth/login') {
        return _json(200, _loginPayload([
          _householdEntry('h1', 'Huis A', current: true),
        ]));
      }
      if (request.method == 'POST' && path == '/auth/households') createCalls++;
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _buildAuth(client, _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
    await tester.enterText(find.byType(TextField).at(1), 'wachtwoord123');
    await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
    await tester.pumpAndSettle();

    // Instellingen openen via de balk onderaan het dashboard (v0.1.17).
    await tapMenuItem(tester, 'Instellingen');

    await tester.scrollUntilVisible(
        find.text('Nieuw huishouden aanmaken'), 300,
        scrollable: _settingsScrollable());
    await tester.ensureVisible(find.text('Nieuw huishouden aanmaken'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(InkWell, 'Nieuw huishouden aanmaken'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Aanmaken'));
    await tester.pump();

    expect(find.text('Geef het huishouden een naam.'), findsOneWidget);
    expect(createCalls, 0);
    // Dialoog blijft open.
    expect(find.text('Annuleren'), findsOneWidget);
  });

  testWidgets(
      'Huishouden verwijderen (OWNER): bevestigen → DELETE → '
      'switch naar eerstvolgende huishouden', (tester) async {
    final calls = <String>[];
    Map<String, dynamic>? switchBody;
    final client = MockClient((request) async {
      final path = request.url.path;
      calls.add('${request.method} $path');
      if (request.method == 'POST' && path == '/auth/login') {
        return _json(200, _loginPayload([
          _householdEntry('hA', 'Huis A', current: true),
          _householdEntry('hB', 'Huis B', role: 'MEMBER'),
        ]));
      }
      if (request.method == 'DELETE' && path == '/auth/households/hA') {
        return http.Response('', 204);
      }
      if (request.method == 'POST' && path == '/auth/switch') {
        switchBody = jsonDecode(request.body) as Map<String, dynamic>;
        return _json(200, _loginPayload([
          _householdEntry('hB', 'Huis B', current: true, role: 'MEMBER'),
        ]));
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _buildAuth(client, _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
    await tester.enterText(find.byType(TextField).at(1), 'wachtwoord123');
    await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
    await tester.pumpAndSettle();

    // Instellingen openen via de balk onderaan het dashboard (v0.1.17).
    await tapMenuItem(tester, 'Instellingen');

    // OWNER van het actieve huishouden: de verwijderknop staat onder de
    // huishoudensopties (Kindprofielen, …, Opslaglocaties).
    await tester.scrollUntilVisible(
        find.text('Verwijder huishouden'), 300,
        scrollable: _settingsScrollable());
    expect(find.text('Verwijder huishouden'), findsOneWidget);

    // Bevestigingsdialoog → "Verwijderen" (de rode FilledButton).
    await tester.ensureVisible(find.text('Verwijder huishouden'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(InkWell, 'Verwijder huishouden'));
    await tester.pumpAndSettle();
    expect(find.text('Huishouden verwijderen?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Verwijderen'));
    await tester.pumpAndSettle();

    // DELETE verstuurd, daarna switch naar het eerstvolgende (hB) — en
    // géén andere switch-calls.
    expect(calls, contains('DELETE /auth/households/hA'));
    expect(calls.where((c) => c == 'POST /auth/switch'), hasLength(1));
    expect(switchBody, {'householdId': 'hB'});
    expect(
        find.text(
            'Huishouden "Huis A" verwijderd. Gewisseld naar "Huis B".'),
        findsOneWidget);

    // Nieuwe sessie: Huis B actief, maar deze user is er LID → de
    // OWNER-knop is niet meer zichtbaar.
    expect(auth.session.currentHousehold?.id, 'hB');
    expect(find.text('Huis B'), findsWidgets);
    expect(find.text('Huis A'), findsNothing);
    expect(find.text('Verwijder huishouden'), findsNothing);
  });

  testWidgets(
      'Eén huishouden (OWNER) verwijderen: bevestigen → DELETE → '
      'sessie 0 huishoudens (geén switch, nog op de instellingen)',
      (tester) async {
    final calls = <String>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      calls.add('${request.method} $path');
      if (request.method == 'POST' && path == '/auth/login') {
        return _json(200, _loginPayload([
          _householdEntry('h1', 'Eenzaam Huishouden', current: true),
        ]));
      }
      if (request.method == 'DELETE' && path == '/auth/households/h1') {
        return http.Response('', 204);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _buildAuth(client, _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
    await tester.enterText(find.byType(TextField).at(1), 'wachtwoord123');
    await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
    await tester.pumpAndSettle();
    // Dashboard met de actieve kaart + menu (hamburger).
    expect(find.text('Eenzaam Huishouden'), findsOneWidget);
    // "Instellingen" is een item in het hamburgermenu (end-drawer).
    await openMenu(tester);
    expect(find.widgetWithText(ListTile, 'Instellingen'), findsOneWidget);

    // Instellingen openen via het hamburgermenu (v0.1.17).
    await tester.tap(find.widgetWithText(ListTile, 'Instellingen'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
        find.text('Verwijder huishouden'), 300,
        scrollable: _settingsScrollable());
    await tester.ensureVisible(find.text('Verwijder huishouden'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(InkWell, 'Verwijder huishouden'));
    await tester.pumpAndSettle();
    expect(find.text('Huishouden verwijderen?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Verwijderen'));
    await tester.pumpAndSettle();

    // DELETE is verstuurd; zonder resterende huishoudens géén switch
    // (de sessie is zelf op het lege huishoudenslijst gezet).
    expect(calls, contains('DELETE /auth/households/h1'));
    expect(calls, isNot(contains('POST /auth/switch')));

    // Actief huishouden = null; we staan op de instellingen-pagina (de top
    // van de route-stack) en de root is óók het instellingen-scherm geworden
    // (0 huishoudens routeert daar naartoe) → géén huishoudens meer te zien.
    expect(auth.session.isLoggedIn, isTrue);
    expect(auth.session.currentHousehold, isNull);
    expect(auth.session.result?.households, isEmpty);
    expect(find.text('Eenzaam Huishouden'), findsNothing);
    // Aanmaken zit nog steeds in de instellingen (niet verdwenen).
    expect(find.widgetWithText(InkWell, 'Nieuw huishouden aanmaken'),
        findsWidgets);
  });

  testWidgets(
      'Lid (niet OWNER) ziet géén verwijderknop onder het actieve huishouden',
      (tester) async {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/auth/login') {
        return _json(200, _loginPayload([
          _householdEntry('h1', 'Huis van Iemand Anders',
              current: true, role: 'MEMBER'),
        ]));
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _buildAuth(client, _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
    await tester.enterText(find.byType(TextField).at(1), 'wachtwoord123');
    await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
    await tester.pumpAndSettle();

    // Instellingen openen via de balk onderaan het dashboard (v0.1.17).
    await tapMenuItem(tester, 'Instellingen');

    // Het actieve huishouden is wél uitgeklapt (sub-items zichtbaar),
    // maar de OWNER-actie ontbreekt.
    await tester.scrollUntilVisible(
        find.text('Kindprofielen'), 300,
        scrollable: _settingsScrollable());
    expect(find.text('Kindprofielen'), findsOneWidget);
    expect(find.text('Verwijder huishouden'), findsNothing);
  });

  testWidgets('Wachtwoord wijzigen: succes (204) → dialoog sluit + bevestiging',
          (tester) async {
    var passwordCall = 0;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/auth/login') {
        return _json(200, _loginPayload([
          _householdEntry('h1', 'Huis', current: true),
        ]));
      }
      if (request.method == 'POST' && path == '/auth/me/password') {
        passwordCall++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        // Beide velden moeten meegaan (niet leeg).
        expect(body['oldPassword'], 'oudWachtwoord1');
        expect(body['newPassword'], 'nieuwWachtwoord1');
        return http.Response('', 204);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _buildAuth(client, _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    // Inloggen.
    await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
    await tester.enterText(find.byType(TextField).at(1), 'wachtwoord123');
    await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
    await tester.pumpAndSettle();

    // Instellingen openen via de balk onderaan het dashboard (v0.1.17).
    await tapMenuItem(tester, 'Instellingen');

    // Dialoog openen + invullen.
    await tester.scrollUntilVisible(
        find.text('Wachtwoord wijzigen'), 300,
        scrollable: _settingsScrollable());
    await tester.tap(find.widgetWithText(InkWell, 'Wachtwoord wijzigen'));
    await tester.pumpAndSettle();
    expect(find.text('Huidig wachtwoord'), findsOneWidget);

    await tester.enterText(
        find.widgetWithText(AppTextField, 'Huidig wachtwoord'), 'oudWachtwoord1');
    await tester.enterText(
        find.widgetWithText(AppTextField, 'Nieuw wachtwoord'), 'nieuwWachtwoord1');
    await tester.enterText(find.widgetWithText(
        AppTextField, 'Nieuw wachtwoord (bevestiging)'), 'nieuwWachtwoord1');
    await tester.pump();

    await tester.tap(find.widgetWithText(FilledButton, 'Wijzigen'));
    await tester.pumpAndSettle();

    // Dialoog gesloten, snackbar getoond, call verstuurd.
    expect(passwordCall, 1);
    expect(find.text('Huidig wachtwoord'), findsNothing);
    expect(find.text('Wachtwoord gewijzigd.'), findsOneWidget);
  });

  testWidgets(
      'Wachtwoord wijzigen: lege submit → validatiefouten, géén API-call',
          (tester) async {
    var passwordCalls = 0;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/auth/login') {
        return _json(200, _loginPayload([
          _householdEntry('h1', 'Huis', current: true),
        ]));
      }
      if (request.method == 'POST' && path == '/auth/me/password') {
        passwordCalls++;
        return http.Response('', 204);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _buildAuth(client, _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
    await tester.enterText(find.byType(TextField).at(1), 'wachtwoord123');
    await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
    await tester.pumpAndSettle();

    // Instellingen openen via de balk onderaan het dashboard (v0.1.17).
    await tapMenuItem(tester, 'Instellingen');

    await tester.scrollUntilVisible(
        find.text('Wachtwoord wijzigen'), 300,
        scrollable: _settingsScrollable());
    await tester.tap(find.widgetWithText(InkWell, 'Wachtwoord wijzigen'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Wijzigen'));
    await tester.pump();

    expect(find.text('Het oude wachtwoord is verplicht.'), findsOneWidget);
    expect(find.text('Het nieuwe wachtwoord is verplicht.'), findsOneWidget);
    expect(find.text('Bevestig het nieuwe wachtwoord.'), findsOneWidget);
    expect(passwordCalls, 0);
    // Dialoog blijft open ("Huidig wachtwoord" is uniek voor de dialoog;
    // "Wachtwoord wijzigen" staat ook in de instellingstile).
    expect(find.text('Huidig wachtwoord'), findsOneWidget);
  });

  testWidgets(
      'Wachtwoord wijzigen: niet-overeenkomstige bevestiging → fout',
          (tester) async {
    var passwordCalls = 0;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/auth/login') {
        return _json(200, _loginPayload([
          _householdEntry('h1', 'Huis', current: true),
        ]));
      }
      if (request.method == 'POST' && path == '/auth/me/password') {
        passwordCalls++;
        return http.Response('', 204);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _buildAuth(client, _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
    await tester.enterText(find.byType(TextField).at(1), 'wachtwoord123');
    await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
    await tester.pumpAndSettle();

    // Instellingen openen via de balk onderaan het dashboard (v0.1.17).
    await tapMenuItem(tester, 'Instellingen');

    await tester.scrollUntilVisible(
        find.text('Wachtwoord wijzigen'), 300,
        scrollable: _settingsScrollable());
    await tester.tap(find.widgetWithText(InkWell, 'Wachtwoord wijzigen'));
    await tester.pumpAndSettle();

    await tester.enterText(
        find.widgetWithText(AppTextField, 'Huidig wachtwoord'), 'oudWachtwoord1');
    await tester.enterText(
        find.widgetWithText(AppTextField, 'Nieuw wachtwoord'), 'nieuwWachtwoord1');
    await tester.enterText(find.widgetWithText(
            AppTextField, 'Nieuw wachtwoord (bevestiging)'),
        'anderWachtwoord1');
    await tester.pump();

    await tester.tap(find.widgetWithText(FilledButton, 'Wijzigen'));
    await tester.pump();

    expect(find.text('Wachtwoorden komen niet overeen.'), findsOneWidget);
    expect(passwordCalls, 0);
  });

  testWidgets(
      'Wachtwoord wijzigen: nieuw = oud → validatiefout, géén API-call',
          (tester) async {
    var passwordCalls = 0;
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/auth/login') {
        return _json(200, _loginPayload([
          _householdEntry('h1', 'Huis', current: true),
        ]));
      }
      if (request.method == 'POST' && path == '/auth/me/password') {
        passwordCalls++;
        return http.Response('', 204);
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _buildAuth(client, _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
    await tester.enterText(find.byType(TextField).at(1), 'wachtwoord123');
    await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
    await tester.pumpAndSettle();

    // Instellingen openen via de balk onderaan het dashboard (v0.1.17).
    await tapMenuItem(tester, 'Instellingen');

    await tester.scrollUntilVisible(
        find.text('Wachtwoord wijzigen'), 300,
        scrollable: _settingsScrollable());
    await tester.tap(find.widgetWithText(InkWell, 'Wachtwoord wijzigen'));
    await tester.pumpAndSettle();

    await tester.enterText(
        find.widgetWithText(AppTextField, 'Huidig wachtwoord'), 'zelfdeWachtwoord1');
    await tester.enterText(
        find.widgetWithText(AppTextField, 'Nieuw wachtwoord'), 'zelfdeWachtwoord1');
    await tester.enterText(find.widgetWithText(
            AppTextField, 'Nieuw wachtwoord (bevestiging)'),
        'zelfdeWachtwoord1');
    await tester.pump();

    await tester.tap(find.widgetWithText(FilledButton, 'Wijzigen'));
    await tester.pump();

    expect(find.text('Moet verschillen van het huidige wachtwoord.'), findsOneWidget);
    expect(passwordCalls, 0);
  });

  testWidgets(
      'Wachtwoord wijzigen: 401 onjuist oud wachtwoord → fout in dialoog',
          (tester) async {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (request.method == 'POST' && path == '/auth/login') {
        return _json(200, _loginPayload([
          _householdEntry('h1', 'Huis', current: true),
        ]));
      }
      if (request.method == 'POST' && path == '/auth/me/password') {
        return _json(401, {
          'code': 'UNAUTHENTICATED',
          'message': 'Het oude wachtwoord is onjuist.',
        });
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    });
    final auth = _buildAuth(client, _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
    await tester.enterText(find.byType(TextField).at(1), 'wachtwoord123');
    await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
    await tester.pumpAndSettle();

    // Instellingen openen via de balk onderaan het dashboard (v0.1.17).
    await tapMenuItem(tester, 'Instellingen');

    await tester.scrollUntilVisible(
        find.text('Wachtwoord wijzigen'), 300,
        scrollable: _settingsScrollable());
    await tester.tap(find.widgetWithText(InkWell, 'Wachtwoord wijzigen'));
    await tester.pumpAndSettle();

    await tester.enterText(
        find.widgetWithText(AppTextField, 'Huidig wachtwoord'), 'verkeerd');
    await tester.enterText(
        find.widgetWithText(AppTextField, 'Nieuw wachtwoord'), 'nieuwWachtwoord1');
    await tester.enterText(find.widgetWithText(
            AppTextField, 'Nieuw wachtwoord (bevestiging)'), 'nieuwWachtwoord1');
    await tester.pump();

    await tester.tap(find.widgetWithText(FilledButton, 'Wijzigen'));
    await tester.pumpAndSettle();

    // Nederlandse API-fout in de dialoog, dialoog blijft open.
    expect(find.text('Het oude wachtwoord is onjuist.'), findsOneWidget);
    expect(find.text('Huidig wachtwoord'), findsOneWidget);
  });

  testWidgets('Wachtwoord-toggle werkt', (tester) async {
    final auth = _buildAuth(MockClient((_) async => _json(404, {})), _freshStore());
    await tester.pumpWidget(MaterialApp(home: LoginPage(auth: auth)));

    final field = tester.widget<TextField>(find.byType(TextField).at(1));
    expect(field.obscureText, isTrue);

    await tester.tap(find.byIcon(Icons.visibility_outlined));
    await tester.pump();

    final after = tester.widget<TextField>(find.byType(TextField).at(1));
    expect(after.obscureText, isFalse);
  });

  testWidgets('Settings is vóór aanmelden bereikbaar (⚙️) en toont de URL',
          (tester) async {
    final auth = _buildAuth(MockClient((_) async => _json(404, {})), _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tapMenuItem(tester, 'Instellingen');

    expect(find.text('Verbinding'), findsOneWidget);
    expect(find.text('Server-URL (gateway)'), findsOneWidget);
    expect(find.text(ApiConfig.defaultBaseUrl), findsOneWidget);
    // Niet-ingelogd: geen account-/sessie-secties.
    expect(find.text('Account'), findsNothing);
    expect(find.text('Sessie'), findsNothing);
  });

  testWidgets('Ongeldige URL wordt afgewezen in de editor', (tester) async {
    final auth = _buildAuth(MockClient((_) async => _json(404, {})), _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tapMenuItem(tester, 'Instellingen');

    await tester.tap(find.widgetWithText(InkWell, 'Server-URL (gateway)'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'niet-geen-url');
    await tester.tap(find.widgetWithText(FilledButton, 'Opslaan'));
    await tester.pump();

    expect(
        find.text('Voer een geldige URL in, bijv. http://localhost:8080'),
        findsOneWidget);
    // Dialog blijft open, URL ongewijzigd. (Bottom sheet — [UrlDialog].)
    expect(find.byType(UrlDialog), findsOneWidget);
    expect(ApiConfig.baseUrl, ApiConfig.defaultBaseUrl);
  });

  testWidgets('Geldige URL wordt bewaard en overleefd door herlaad',
          (tester) async {
    final auth = _buildAuth(MockClient((_) async => _json(404, {})), _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tapMenuItem(tester, 'Instellingen');
    await tester.tap(find.widgetWithText(InkWell, 'Server-URL (gateway)'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField),
      'http://192.168.1.50:8080/', // trailing slash moet genormaliseerd worden
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Opslaan'));
    await tester.pumpAndSettle();

    expect(ApiConfig.baseUrl, 'http://192.168.1.50:8080');
    // De tile toont de nieuwe URL.
    expect(find.text('http://192.168.1.50:8080'), findsOneWidget);

    // Lokaal bewaard: herladen herinnert de waarde.
    ApiConfig.resetForTests();
    await ApiConfig.load();
    expect(ApiConfig.baseUrl, 'http://192.168.1.50:8080');
  });

  testWidgets('Donkere-modus-toggle wisselt het app-thema én overleeft',
          (tester) async {
    final auth = _buildAuth(MockClient((_) async => _json(404, {})), _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tapMenuItem(tester, 'Instellingen');

    // Start in systeemmodus.
    var material = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(material.themeMode, ThemeMode.system);

    // Toggle aan → direct donker (geen herstart nodig).
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    material = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(material.themeMode, ThemeMode.dark);
    final brightness =
        Theme.of(tester.element(find.text('Instellingen · Verbinding')))
            .brightness;
    expect(brightness, Brightness.dark);

    // Toggle uit → weer licht.
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    material = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(material.themeMode, ThemeMode.light);

    // Lokaal bewaard: herladen herinnert de laatste keuze.
    AppTheme.resetForTests();
    await AppTheme.setMode(ThemeMode.dark);
    AppTheme.resetForTests();
    await AppTheme.load();
    expect(AppTheme.mode, ThemeMode.dark);
  });

  testWidgets(
      'Donkere-modus-toggle toont "aan" bij systeemmodus + donker OS (regressie)',
      (tester) async {
    // OS in dark mode zetten: de app volgt het systeem → de toggle moet
    // ook "aan" tonen, ook al is de opgeslagen modus ThemeMode.system.
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(() =>
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.light);
    final auth = _buildAuth(MockClient((_) async => _json(404, {})), _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tapMenuItem(tester, 'Instellingen');

    // App staat inderdaad donker (systeemmodus + donker OS).
    final material = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(material.themeMode, ThemeMode.system);
    expect(
        Theme.of(tester.element(find.text('Instellingen · Verbinding')))
            .brightness,
        Brightness.dark);

    // Regressie: toggle toonde vroeger "uit" omdat de opgeslagen modus
    // `ThemeMode.system` is. Nu moet de schakelaar de effectieve toestand
    // ("donker") tonen.
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(find.text('Donkere modus'), findsOneWidget);
    expect(find.text('uit'), findsNothing);

    AppTheme.resetForTests();
  });

  // ── Wachtwoord vergeten + reset (API.md §3 v0.1.4) ──────────────────

  group('Wachtwoord vergeten (API.md §3 v0.1.4)', () {
    testWidgets('dialoog opent met e-mailveld + annuleren', (tester) async {
      final auth =
          _buildAuth(MockClient((_) async => _json(404, {})), _freshStore());
      await tester.pumpWidget(MyApp(auth: auth));

      await tester.tap(find.widgetWithText(TextButton, 'Wachtwoord vergeten?'));
      await tester.pumpAndSettle();

      // Bottom sheet (niet meer AlertDialog): zoeken binnen [ForgotPasswordDialog].
      expect(
          find.widgetWithText(ForgotPasswordDialog, 'Wachtwoord vergeten?'),
          findsOneWidget);
      expect(_dialogEmailField(), findsOneWidget);
      expect(
          find.widgetWithText(ForgotPasswordDialog, 'Annuleren'), findsOneWidget);
      expect(
          find.widgetWithText(ForgotPasswordDialog, 'Verstuur resetlink'),
          findsOneWidget);
    });

    testWidgets(
        'geldige e-mail op het loginscherm wordt geprefilled in de dialoog',
        (tester) async {
      final auth =
          _buildAuth(MockClient((_) async => _json(404, {})), _freshStore());
      await tester.pumpWidget(MyApp(auth: auth));

      await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
      await tester.tap(find.widgetWithText(TextButton, 'Wachtwoord vergeten?'));
      await tester.pumpAndSettle();

      expect(_dialogEmailField(), findsOneWidget);
      final field = tester.widget<TextField>(_dialogEmailField());
      expect(field.controller!.text, 'tonyl@voorbeeld.be');
    });

    testWidgets('ongeldige e-mail → validatiefout, géén API-call', (tester) async {
      var requestCalls = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/password-reset/request') requestCalls++;
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());
      await tester.pumpWidget(MyApp(auth: auth));

      await tester.tap(find.widgetWithText(TextButton, 'Wachtwoord vergeten?'));
      await tester.pumpAndSettle();

      await tester.enterText(_dialogEmailField(), 'ongeldig-adres');
      await tester.tap(find.widgetWithText(FilledButton, 'Verstuur resetlink'));
      await tester.pump();

      expect(find.text('Voer een geldig e-mailadres in.'), findsOneWidget);
      expect(requestCalls, 0);
      // Dialoog blijft open.
      expect(
          find.widgetWithText(ForgotPasswordDialog, 'Annuleren'), findsOneWidget);
    });

    testWidgets(
        'geldige e-mail → POST /auth/password-reset/request → "check je inbox"',
        (tester) async {
      var requestCalls = 0;
      Map<String, dynamic>? seenBody;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/password-reset/request') {
          requestCalls++;
          seenBody = jsonDecode(request.body) as Map<String, dynamic>;
          return _json(202, {
            'message':
                'Als dit e-mailadres aan een account is gekoppeld, sturen we een link.',
          });
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());
      await tester.pumpWidget(MyApp(auth: auth));

      await tester.tap(find.widgetWithText(TextButton, 'Wachtwoord vergeten?'));
      await tester.pumpAndSettle();

      await tester.enterText(_dialogEmailField(), 'tonyl@voorbeeld.be');
      await tester.tap(find.widgetWithText(FilledButton, 'Verstuur resetlink'));
      await tester.pumpAndSettle();

      expect(requestCalls, 1);
      expect(seenBody, {'email': 'tonyl@voorbeeld.be'});
      // Anti-lek: dialoog toont ongetwijfeld de inbox-bevestiging.
      expect(find.textContaining('Check je inbox'), findsOneWidget);
      expect(find.widgetWithText(ForgotPasswordDialog, 'Sluiten'), findsOneWidget);
      // Het e-mailveld + Verstuur-knop zijn weg.
      expect(find.widgetWithText(ForgotPasswordDialog, 'Annuleren'), findsNothing);
      expect(find.widgetWithText(ForgotPasswordDialog, 'Verstuur resetlink'),
          findsNothing);
    });
  });

  group('ResetPasswordPage (API.md §3 v0.1.4 + v0.1.8)', () {
    testWidgets(
        'deep-link: geldige token (status 204) → wachtwoordvelden zichtbaar, '
        'token wordt NIET getoond (v0.1.8)', (tester) async {
      final client = MockClient((request) async {
        if (request.method == 'GET' && request.url.path.endsWith('/status')) {
          return http.Response('', 204);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());

      final resetLink = ResetLink()..open('token-abc');
      await tester.pumpWidget(MyApp(auth: auth, resetLink: resetLink));
      await tester.pumpAndSettle();

      // Reset-scherm staat vóór de login-routing.
      expect(find.text('Kies een nieuw wachtwoord'), findsOneWidget);
      expect(find.text('Welkom terug'), findsNothing);
      // De token is reeds verkregen (deep link) en wordt níet getoond:
      // er is géén token-veld meer (v0.1.6/0.1.8: geen "handmatige modus").
      expect(
          find.widgetWithText(AppTextField, 'Reset-link of token uit de e-mail'),
          findsNothing);
      expect(find.widgetWithText(AppTextField, 'Nieuw wachtwoord'), findsOneWidget);
      expect(
          find.widgetWithText(AppTextField, 'Herhaal nieuw wachtwoord'),
          findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Wachtwoord resetten'),
          findsOneWidget);
    });

    testWidgets(
        'deep-link: lege submit → wachtwoordvalidatiefouten, géén call',
        (tester) async {
      var confirmCalls = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/password-reset/confirm') confirmCalls++;
        if (request.method == 'GET' && request.url.path.endsWith('/status')) {
          return http.Response('', 204);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());

      final resetLink = ResetLink()..open('token-abc');
      await tester.pumpWidget(MyApp(auth: auth, resetLink: resetLink));
      await tester.pumpAndSettle();

      await tester
          .ensureVisible(find.widgetWithText(FilledButton, 'Wachtwoord resetten'));
      await tester.tap(find.widgetWithText(FilledButton, 'Wachtwoord resetten'));
      await tester.pump();

      expect(find.text('Wachtwoord is verplicht.'), findsOneWidget);
      expect(find.text('Herhaal het wachtwoord.'), findsOneWidget);
      expect(confirmCalls, 0);
    });

    testWidgets(
        'v0.1.8: token na code-check → confirm 204 → snackbar + onDone '
        '(body {token, newPassword})', (tester) async {
      var confirmCalls = 0;
      Map<String, dynamic>? seenBody;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/password-reset/confirm') {
          confirmCalls++;
          seenBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response('', 204);
        }
        if (request.method == 'GET' && request.url.path.endsWith('/status')) {
          return http.Response('', 204);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());

      // De "Wachtwoord vergeten"-dialoog gaf deze gemitte token (code +
      // e-mailadres gecheckt) — het scherm gebruikt die voor confirm.
      var onDoneCalled = false;
      await tester.pumpWidget(MaterialApp(
        home: ResetPasswordPage(
          auth: auth,
          initialToken: 'gemitteToken',
          onDone: () => onDoneCalled = true,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(
          find.widgetWithText(AppTextField, 'Nieuw wachtwoord'),
          'nieuwWachtwoord1');
      await tester.enterText(
          find.widgetWithText(AppTextField, 'Herhaal nieuw wachtwoord'),
          'nieuwWachtwoord1');

      await tester
          .ensureVisible(find.widgetWithText(FilledButton, 'Wachtwoord resetten'));
      await tester.tap(find.widgetWithText(FilledButton, 'Wachtwoord resetten'));
      await tester.pumpAndSettle();

      expect(confirmCalls, 1);
      expect(seenBody, {
        'token': 'gemitteToken',
        'newPassword': 'nieuwWachtwoord1',
      });
      expect(find.text('Wachtwoord gewijzigd — log in met je nieuwe wachtwoord.'),
          findsOneWidget);
      expect(onDoneCalled, isTrue);
    });

    testWidgets(
        'v0.1.8: lege submit met geldige token → alleen wachtwoord-fouten, géén call',
        (tester) async {
      var confirmCalls = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/password-reset/confirm') confirmCalls++;
        if (request.method == 'GET' && request.url.path.endsWith('/status')) {
          return http.Response('', 204);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());

      await tester.pumpWidget(MaterialApp(
        home: ResetPasswordPage(
          auth: auth,
          initialToken: 'gemitteToken',
          onDone: () {},
        ),
      ));
      await tester.pumpAndSettle();

      await tester
          .ensureVisible(find.widgetWithText(FilledButton, 'Wachtwoord resetten'));
      await tester.tap(find.widgetWithText(FilledButton, 'Wachtwoord resetten'));
      await tester.pump();

      expect(find.text('Wachtwoord is verplicht.'), findsOneWidget);
      expect(find.text('Herhaal het wachtwoord.'), findsOneWidget);
      expect(confirmCalls, 0);
    });

    testWidgets(
        'deep-link flow: 204 → terug naar login-scherm + groene snackbar',
        (tester) async {
      var confirmCalls = 0;
      Map<String, dynamic>? seenBody;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/password-reset/confirm') {
          confirmCalls++;
          seenBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response('', 204);
        }
        // v0.1.5: statuscheck bij appstart (204 = geldige link).
        if (request.method == 'GET' && request.url.path.endsWith('/status')) {
          return http.Response('', 204);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());

      final resetLink = ResetLink()..open('token-abc');
      await tester.pumpWidget(MyApp(auth: auth, resetLink: resetLink));
      // Statuscheck (v0.1.5) laten aflopen → submit-knop weer actief.
      await tester.pump();

      await tester.enterText(
          find.widgetWithText(AppTextField, 'Nieuw wachtwoord'),
          'nieuwWachtwoord1');
      await tester.enterText(
          find.widgetWithText(AppTextField, 'Herhaal nieuw wachtwoord'),
          'nieuwWachtwoord1');
      await tester.tap(find.widgetWithText(FilledButton, 'Wachtwoord resetten'));
      await tester.pumpAndSettle();

      expect(confirmCalls, 1);
      expect(seenBody, {
        'token': 'token-abc',
        'newPassword': 'nieuwWachtwoord1',
      });
      // onDone → resetLink.clear() → app valt terug op de login.
      expect(find.text('Welkom terug'), findsOneWidget);
      expect(find.text('Wachtwoord gewijzigd — log in met je nieuwe wachtwoord.'),
          findsOneWidget);
    });

    testWidgets(
        'confirm 410 → Nederlandse API-fout in het scherm, scherm blijft open',
        (tester) async {
      final client = MockClient((request) async {
        if (request.url.path == '/auth/password-reset/confirm') {
          return _json(410, {
            'code': 'GONE',
            'message': 'Deze link is verlopen — vraag een nieuwe aan.',
          });
        }
        if (request.method == 'GET' && request.url.path.endsWith('/status')) {
          return http.Response('', 204);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());

      var onDoneCalled = false;
      await tester.pumpWidget(MaterialApp(
        home: ResetPasswordPage(
          auth: auth,
          initialToken: 'verlopen-token',
          onDone: () => onDoneCalled = true,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(
          find.widgetWithText(AppTextField, 'Nieuw wachtwoord'),
          'nieuwWachtwoord1');
      await tester.enterText(
          find.widgetWithText(AppTextField, 'Herhaal nieuw wachtwoord'),
          'nieuwWachtwoord1');

      await tester
          .ensureVisible(find.widgetWithText(FilledButton, 'Wachtwoord resetten'));
      await tester.tap(find.widgetWithText(FilledButton, 'Wachtwoord resetten'));
      await tester.pumpAndSettle();

      expect(find.text('Deze link is verlopen — vraag een nieuwe aan.'),
          findsOneWidget);
      // Scherm blijft open, onDone is níet aangeroepen.
      expect(find.text('Kies een nieuw wachtwoord'), findsOneWidget);
      expect(onDoneCalled, isFalse);
    });

    testWidgets(
        'confirm 409 → Nederlandse API-fout in het scherm, scherm blijft open',
        (tester) async {
      final client = MockClient((request) async {
        if (request.url.path == '/auth/password-reset/confirm') {
          return _json(409, {
            'code': 'CONFLICT',
            'message': 'Deze link is al gebruikt — vraag een nieuwe aan.',
          });
        }
        if (request.method == 'GET' && request.url.path.endsWith('/status')) {
          return http.Response('', 204);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());

      var onDoneCalled = false;
      await tester.pumpWidget(MaterialApp(
        home: ResetPasswordPage(
          auth: auth,
          initialToken: 'gebruikte-token',
          onDone: () => onDoneCalled = true,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(
          find.widgetWithText(AppTextField, 'Nieuw wachtwoord'),
          'nieuwWachtwoord1');
      await tester.enterText(
          find.widgetWithText(AppTextField, 'Herhaal nieuw wachtwoord'),
          'nieuwWachtwoord1');

      await tester
          .ensureVisible(find.widgetWithText(FilledButton, 'Wachtwoord resetten'));
      await tester.tap(find.widgetWithText(FilledButton, 'Wachtwoord resetten'));
      await tester.pumpAndSettle();

      expect(find.text('Deze link is al gebruikt — vraag een nieuwe aan.'),
          findsOneWidget);
      expect(find.text('Kies een nieuw wachtwoord'), findsOneWidget);
      expect(onDoneCalled, isFalse);
    });

    // ── v0.1.5: fout vóór invoer van credentials (status-endpoint) ─────

    testWidgets(
        'deep-link: token al gebruikt (status 409) → fout vóór wachtwoordvelden',
        (tester) async {
      var statusCalls = 0;
      var confirmCalls = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/password-reset/confirm') {
          confirmCalls++;
          return _json(409, {
            'code': 'CONFLICT',
            'message': 'Deze link is al gebruikt — vraag een nieuwe aan.',
          });
        }
        if (request.method == 'GET' && request.url.path.endsWith('/status')) {
          statusCalls++;
          return _json(409, {
            'code': 'CONFLICT',
            'message': 'Deze link is al gebruikt — vraag een nieuwe aan.',
          });
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());
      final resetLink = ResetLink()..open('gebruikte-token');
      await tester.pumpWidget(MyApp(
        auth: auth,
        resetLink: resetLink,
      ));
      await tester.pumpAndSettle();

      // De statuscheck is bij start gebeurd (geen wachtwoord ingetypt!).
      expect(statusCalls, 1);
      expect(confirmCalls, 0);
      // Fout is zichtbaar — vóórdat de gebruiker iets heeft ingevoerd.
      expect(find.text('Deze link is al gebruikt — vraag een nieuwe aan.'),
          findsOneWidget);
      // Wachtwoordvelden én reset-knop zijn afgezet.
      expect(find.widgetWithText(AppTextField, 'Nieuw wachtwoord'), findsNothing);
      expect(
          find.widgetWithText(AppTextField, 'Herhaal nieuw wachtwoord'),
          findsNothing);
      expect(find.widgetWithText(FilledButton, 'Wachtwoord resetten'), findsNothing);

      // Terug naar inloggen blijft mogelijk (MyApp onDone = resetLink.clear()
      // → app valt terug op het loginscherm).
      await tester.tap(find.widgetWithText(FilledButton, 'Terug naar inloggen'));
      await tester.pumpAndSettle();
      expect(find.text('Welkom terug'), findsOneWidget);
    });

    testWidgets(
        'deep-link: token verlopen (status 410) → fout vóór wachtwoordvelden',
        (tester) async {
      final client = MockClient((request) async {
        if (request.method == 'GET' && request.url.path.endsWith('/status')) {
          return _json(410, {
            'code': 'GONE',
            'message': 'Deze link is verlopen — vraag een nieuwe aan.',
          });
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());
      final resetLink = ResetLink()..open('verlopen-token');
      await tester.pumpWidget(MyApp(auth: auth, resetLink: resetLink));
      await tester.pumpAndSettle();

      expect(find.text('Deze link is verlopen — vraag een nieuwe aan.'),
          findsOneWidget);
      expect(find.widgetWithText(AppTextField, 'Nieuw wachtwoord'), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Wachtwoord resetten'), findsNothing);
      expect(
          find.widgetWithText(FilledButton, 'Terug naar inloggen'), findsOneWidget);
    });

    testWidgets(
        'v0.1.8: gemitte token al gebruikt (status 409) → fout vóór wachtwoordvelden',
        (tester) async {
      var confirmCalls = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/password-reset/confirm') {
          confirmCalls++;
          return _json(409, {
            'code': 'CONFLICT',
            'message': 'Deze link is al gebruikt — vraag een nieuwe aan.',
          });
        }
        if (request.method == 'GET' && request.url.path.endsWith('/status')) {
          return _json(409, {
            'code': 'CONFLICT',
            'message': 'Deze link is al gebruikt — vraag een nieuwe aan.',
          });
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());
      await tester.pumpWidget(MaterialApp(
        home: ResetPasswordPage(
          auth: auth,
          initialToken: 'gemitte-token',
          onDone: () {},
        ),
      ));
      // Statuscheck gebeurt bij start (geen wachtwoord ingetypt).
      await tester.pumpAndSettle();

      expect(find.text('Deze link is al gebruikt — vraag een nieuwe aan.'),
          findsOneWidget);
      // Wachtwoordvelden + reset-knop afgezet; géén confirm-call.
      expect(find.widgetWithText(AppTextField, 'Nieuw wachtwoord'), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Wachtwoord resetten'), findsNothing);
      expect(confirmCalls, 0);
    });

    testWidgets(
        'deep-link: geldige token (status 204) → wachtwoordvelden wel zichtbaar',
        (tester) async {
      final client = MockClient((request) async {
        if (request.method == 'GET' && request.url.path.endsWith('/status')) {
          return http.Response('', 204);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());
      final resetLink = ResetLink()..open('geldige-token');
      await tester.pumpWidget(MyApp(auth: auth, resetLink: resetLink));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(AppTextField, 'Nieuw wachtwoord'), findsOneWidget);
      expect(
          find.widgetWithText(AppTextField, 'Herhaal nieuw wachtwoord'),
          findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Wachtwoord resetten'), findsOneWidget);
    });

    // ── Code-flow (API.md §3 v0.1.8): e-mail + code → gemitte token ────

    testWidgets(
        'code-flow: e-mail → code → verify-code {email, code} 200 + token → '
        'reset-scherm opent met de gemitte token', (tester) async {
      var requestCalls = 0;
      Map<String, dynamic>? seenVerifyBody;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/password-reset/request') {
          requestCalls++;
          return _json(202, {
            'message':
                'Als dit e-mailadres aan een account is gekoppeld, is er een '
                'e-mail met een link gestuurd om je wachtwoord te resetten.'
          });
        }
        if (request.url.path == '/auth/password-reset/verify-code') {
          seenVerifyBody = jsonDecode(request.body) as Map<String, dynamic>;
          return _json(200, {'token': 'gemitteToken'});
        }
        if (request.method == 'GET' && request.url.path.endsWith('/status')) {
          return http.Response('', 204);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());

      // Loginscherm → "Wachtwoord vergeten?" → dialoog.
      await tester.pumpWidget(MaterialApp(home: LoginPage(auth: auth)));
      await tester.tap(find.text('Wachtwoord vergeten?'));
      await tester.pumpAndSettle();

      // Fase 1: e-mailadres → request (altijd 202, anti-lek).
      await tester.enterText(_dialogEmailField(), 'tonyl@voorbeeld.be');
      await tester.tap(find.widgetWithText(FilledButton, 'Verstuur resetlink'));
      await tester.pumpAndSettle();
      expect(requestCalls, 1);

      // Fase 2: code → verify-code met e-mail + code → gemitte token.
      await tester.enterText(
          find.widgetWithText(TextField, '6-cijferige code uit de e-mail'),
          '482913');
      await tester.tap(find.widgetWithText(FilledButton, 'Wachtwoord wijzigen'));
      await tester.pumpAndSettle();

      // Body = email + code (samen de machtiging).
      expect(seenVerifyBody, {
        'email': 'tonyl@voorbeeld.be',
        'code': '482913',
      });
      // Dialoog sluit; het reset-scherm opent met de gemitte token en de
      // wachtwoordvelden zijn direct bereikbaar (status 204).
      expect(find.text('Kies een nieuw wachtwoord'), findsOneWidget);
      expect(find.widgetWithText(AppTextField, 'Nieuw wachtwoord'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Wachtwoord resetten'), findsOneWidget);
    });

    testWidgets(
        'code-flow: verify-code 404 (code van ander adres) → fout in de dialoog, '
        'géén reset-scherm', (tester) async {
      final client = MockClient((request) async {
        if (request.url.path == '/auth/password-reset/request') {
          return _json(202, {
            'message':
                'Als dit e-mailadres aan een account is gekoppeld, is er een '
                'e-mail met een link gestuurd om je wachtwoord te resetten.'
          });
        }
        if (request.url.path == '/auth/password-reset/verify-code') {
          // Zelfde 404 als een onbekende code (géén leak van welk deel faalde).
          return _json(404, {
            'code': 'RESOURCE_NOT_FOUND',
            'message':
                'Deze code is niet (meer) geldig. Vul de meest recente code uit de '
                    'reset-e-mail in of vraag een nieuwe aan.',
          });
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());

      await tester.pumpWidget(MaterialApp(home: LoginPage(auth: auth)));
      await tester.tap(find.text('Wachtwoord vergeten?'));
      await tester.pumpAndSettle();

      await tester.enterText(_dialogEmailField(), 'tonyl@voorbeeld.be');
      await tester.tap(find.widgetWithText(FilledButton, 'Verstuur resetlink'));
      await tester.pumpAndSettle();

      await tester.enterText(
          find.widgetWithText(TextField, '6-cijferige code uit de e-mail'),
          '000000');
      await tester.tap(find.widgetWithText(FilledButton, 'Wachtwoord wijzigen'));
      await tester.pumpAndSettle();

      // Nederlandse fout is zichtbaar; de dialoog blijft open (fase 2)…
      expect(
          find.text('Deze code is niet (meer) geldig. Vul de meest recente '
              'code uit de reset-e-mail in of vraag een nieuwe aan.'),
          findsOneWidget);
      expect(find.textContaining('Check je inbox'), findsOneWidget);
      // …en het reset-scherm is géén opengaan.
      expect(find.text('Kies een nieuw wachtwoord'), findsNothing);
    });
  });
}
