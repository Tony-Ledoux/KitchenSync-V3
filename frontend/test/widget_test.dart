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
import 'package:frontend/core/data/token_backend.dart';
import 'package:frontend/core/data/token_store.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/auth/data/reset_link.dart';
import 'package:frontend/features/auth/pages/login_page.dart';
import 'package:frontend/features/auth/pages/reset_password_page.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/app.dart';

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
}) {
  return {
    'householdId': id,
    'name': name,
    'role': 'OWNER',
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

/// Het e-mailveld in de reset-dialoog (het loginscherm heeft ook een
/// AppTextField met label "E-mail" — dus zoeken binnen de dialoog).
Finder _dialogEmailField() => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );

void main() {
  setUp(() {
    // Nieuw async-API: in-memory store als platformimplementatie (geen
    // method channel in de tests), net als `setMockInitialValues` destijds.
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    ApiConfig.resetForTests();
    AppTheme.resetForTests();
  });

  tearDown(() {
    SharedPreferencesAsyncPlatform.instance = null;
    AppTheme.resetForTests();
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
      'Eén huishouden: login → app-scherm → uitloggen (via API)',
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

    // App-scherm (instellingen) met de echte user + huishouden uit de API.
    expect(find.text('Instellingen'), findsOneWidget);
    expect(find.text('Tony Lievens'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Het huishouden van Tony'), 200);
    expect(find.text('Het huishouden van Tony'), findsOneWidget);
    expect(calls.last, 'POST /auth/login');

    // Uitloggen via bevestigingsdialog (tile ligt onderin de lazy ListView).
    await tester.scrollUntilVisible(find.text('Uitloggen'), 200);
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
      'Geen huishoudens: login → setup → aanmaken → app-scherm',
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

    // Setup-scherm (0 huishoudens).
    expect(find.text('Begin met een huishouden'), findsOneWidget);

    // Huishouden aanmaken → login-payload → app-scherm.
    await tester.enterText(find.byType(TextField), 'Testhuis');
    await tester.tap(find.widgetWithText(FilledButton, 'Huishouden aanmaken'));
    await tester.pumpAndSettle();

    expect(find.text('Instellingen'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Testhuis'), 200);
    expect(find.text('Testhuis'), findsOneWidget);
  });

  testWidgets(
      'Meerdere huishoudens: login → kiezen → switch → app-scherm',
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

    // Setup-scherm (2+ huishoudens): beide te zien, nog geen actief.
    expect(find.text('Kies een huishouden'), findsOneWidget);
    expect(find.text('Huis A'), findsOneWidget);
    expect(find.text('Huis B'), findsOneWidget);

    // Huis B kiezen → switch-call → app-scherm met Huis B actief.
    await tester.tap(find.widgetWithText(ListTile, 'Huis B'));
    await tester.pumpAndSettle();

    expect(find.text('Instellingen'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Huis B'), 200);
    expect(find.text('Huis B'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('actief'), 200);
    expect(find.text('actief'), findsOneWidget);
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

    // Dialoog openen + invullen.
    await tester.scrollUntilVisible(find.text('Wachtwoord wijzigen'), 300);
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

    await tester.scrollUntilVisible(find.text('Wachtwoord wijzigen'), 300);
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

    await tester.scrollUntilVisible(find.text('Wachtwoord wijzigen'), 300);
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

    await tester.scrollUntilVisible(find.text('Wachtwoord wijzigen'), 300);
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

    await tester.scrollUntilVisible(find.text('Wachtwoord wijzigen'), 300);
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

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();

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

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(InkWell, 'Server-URL (gateway)'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'niet-geen-url');
    await tester.tap(find.widgetWithText(FilledButton, 'Opslaan'));
    await tester.pump();

    expect(
        find.text('Voer een geldige URL in, bijv. http://localhost:8080'),
        findsOneWidget);
    // Dialog blijft open, URL ongewijzigd.
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(ApiConfig.baseUrl, ApiConfig.defaultBaseUrl);
  });

  testWidgets('Geldige URL wordt bewaard en overleefd door herlaad',
          (tester) async {
    final auth = _buildAuth(MockClient((_) async => _json(404, {})), _freshStore());
    await tester.pumpWidget(MyApp(auth: auth));

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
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

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();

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

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();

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

      expect(
          find.widgetWithText(AlertDialog, 'Wachtwoord vergeten?'), findsOneWidget);
      expect(_dialogEmailField(), findsOneWidget);
      expect(find.widgetWithText(AlertDialog, 'Annuleren'), findsOneWidget);
      expect(find.widgetWithText(AlertDialog, 'Verstuur resetlink'), findsOneWidget);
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
      expect(find.widgetWithText(AlertDialog, 'Annuleren'), findsOneWidget);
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
      expect(find.widgetWithText(AlertDialog, 'Sluiten'), findsOneWidget);
      // Het e-mailveld + Verstuur-knop zijn weg.
      expect(find.widgetWithText(AlertDialog, 'Annuleren'), findsNothing);
      expect(find.widgetWithText(AlertDialog, 'Verstuur resetlink'), findsNothing);
    });
  });

  group('ResetPasswordPage (API.md §3 v0.1.4)', () {
    testWidgets(
        'deep-link token: token-veld zichtbaar + geprefilled (v0.1.6); '
        'lege submit → validatiefouten, géén call', (tester) async {
      var confirmCalls = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/password-reset/confirm') confirmCalls++;
        // v0.1.5: de app checkt eerst de status van de link (204 = geldig).
        if (request.method == 'GET' && request.url.path.endsWith('/status')) {
          return http.Response('', 204);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());

      final resetLink = ResetLink()..open('token-abc');
      await tester.pumpWidget(MyApp(auth: auth, resetLink: resetLink));
      // Statuscheck (v0.1.5) laten aflopen → submit-knop weer actief/naamloos.
      await tester.pump();

      // Reset-scherm staat vóór de login-routing.
      expect(find.text('Kies een nieuw wachtwoord'), findsOneWidget);
      expect(find.text('Welkom terug'), findsNothing);
      // v0.1.6: het token-veld is nu óók bij deep-link zichtbaar — geprefilled
      // met de deep-link token en bewerkbaar (user mag de token corrigeren).
      final tokenField = find.widgetWithText(
          AppTextField, 'Reset-link of token uit de e-mail');
      expect(tokenField, findsOneWidget);
      final tokenTextField = tester.widget<TextField>(find.descendant(
          of: tokenField, matching: find.byType(TextField)));
      expect(tokenTextField.controller!.text, 'token-abc');

      await tester.tap(find.widgetWithText(FilledButton, 'Wachtwoord resetten'));
      await tester.pump();

      expect(find.text('Wachtwoord is verplicht.'), findsOneWidget);
      expect(find.text('Herhaal het wachtwoord.'), findsOneWidget);
      expect(confirmCalls, 0);
    });

    testWidgets(
        'handmatige modus: volledige link plakken → confirm met afgeleide token; '
        '204 → snackbar + onDone', (tester) async {
      var confirmCalls = 0;
      Map<String, dynamic>? seenBody;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/password-reset/confirm') {
          confirmCalls++;
          seenBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response('', 204);
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());

      var onDoneCalled = false;
      await tester.pumpWidget(MaterialApp(
        home: ResetPasswordPage(
          auth: auth,
          onDone: () => onDoneCalled = true,
        ),
      ));

      // Handmatige modus: token-veld zichtbaar.
      final tokenField = find.widgetWithText(
          AppTextField, 'Reset-link of token uit de e-mail');
      expect(tokenField, findsOneWidget);

      // Volledige reset-link (niet alleen de token) wordt geparseerd.
      await tester.enterText(tokenField,
          'http://localhost:3000/reset-password/abc123');
      await tester.enterText(
          find.widgetWithText(AppTextField, 'Nieuw wachtwoord'),
          'nieuwWachtwoord1');
      await tester.enterText(
          find.widgetWithText(AppTextField, 'Herhaal nieuw wachtwoord'),
          'nieuwWachtwoord1');

      // Knop kan off-screen zijn (800×600 test-viewport + extra token-veld).
      await tester
          .ensureVisible(find.widgetWithText(FilledButton, 'Wachtwoord resetten'));
      await tester.tap(find.widgetWithText(FilledButton, 'Wachtwoord resetten'));
      await tester.pumpAndSettle();

      expect(confirmCalls, 1);
      expect(seenBody, {
        'token': 'abc123',
        'newPassword': 'nieuwWachtwoord1',
      });
      expect(find.text('Wachtwoord gewijzigd — log in met je nieuwe wachtwoord.'),
          findsOneWidget);
      expect(onDoneCalled, isTrue);
    });

    testWidgets(
        'handmatige modus: lege submit → token-fout + wachtwoord-fouten, géén call',
        (tester) async {
      var confirmCalls = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/password-reset/confirm') confirmCalls++;
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());

      await tester.pumpWidget(MaterialApp(
        home: ResetPasswordPage(auth: auth, onDone: () {}),
      ));

      await tester
          .ensureVisible(find.widgetWithText(FilledButton, 'Wachtwoord resetten'));
      await tester.tap(find.widgetWithText(FilledButton, 'Wachtwoord resetten'));
      await tester.pump();

      expect(find.text('Plak de link of token uit de e-mail.'), findsOneWidget);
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
        '410 verlopen → Nederlandse API-fout in het scherm, scherm blijft open',
        (tester) async {
      final client = MockClient((request) async {
        if (request.url.path == '/auth/password-reset/confirm') {
          return _json(410, {
            'code': 'GONE',
            'message': 'Deze link is verlopen — vraag een nieuwe aan.',
          });
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());

      var onDoneCalled = false;
      await tester.pumpWidget(MaterialApp(
        home: ResetPasswordPage(auth: auth, onDone: () => onDoneCalled = true),
      ));

      await tester.enterText(find.widgetWithText(
          AppTextField, 'Reset-link of token uit de e-mail'), 'verlopen-token');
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
        '409 al gebruikt → Nederlandse API-fout in het scherm, scherm blijft open',
        (tester) async {
      final client = MockClient((request) async {
        if (request.url.path == '/auth/password-reset/confirm') {
          return _json(409, {
            'code': 'CONFLICT',
            'message': 'Deze link is al gebruikt — vraag een nieuwe aan.',
          });
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());

      var onDoneCalled = false;
      await tester.pumpWidget(MaterialApp(
        home: ResetPasswordPage(auth: auth, onDone: () => onDoneCalled = true),
      ));

      await tester.enterText(find.widgetWithText(
          AppTextField, 'Reset-link of token uit de e-mail'), 'gebruikte-token');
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
        'handmatige modus: Enter op token-veld (status 409) → fout vóór wachtwoordvelden',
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
        home: ResetPasswordPage(auth: auth, onDone: () {}),
      ));

      // Token plakken + Enter (Next) → statuscheck, nog vóór het wachtwoord.
      await tester.enterText(
          find.widgetWithText(AppTextField, 'Reset-link of token uit de e-mail'),
          'gebruikte-token');
      await tester.testTextInput.receiveAction(TextInputAction.next);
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

    testWidgets(
        'v0.1.6: deep-link 409 → token handmatig corrigeren + Enter → velden re-openen',
        (tester) async {
      var confirmCalls = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/auth/password-reset/confirm') {
          confirmCalls++;
          return http.Response('', 204);
        }
        // Eerste token (deep link) = al gebruikt; tweede (handmatig) = geldig.
        if (request.method == 'GET' && request.url.path.endsWith('/status')) {
          final token = request.url.path.split('/')[3];
          return token == 'nieuwe-geldige-token'
              ? http.Response('', 204)
              : _json(409, {
                  'code': 'CONFLICT',
                  'message': 'Deze link is al gebruikt — vraag een nieuwe aan.',
                });
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });
      final auth = _buildAuth(client, _freshStore());
      final resetLink = ResetLink()..open('gebruikte-token');
      await tester.pumpWidget(MyApp(auth: auth, resetLink: resetLink));
      await tester.pumpAndSettle();

      // Diepe link: de al-gebruikte token is geprefilled, fout is zichtbaar
      // en de wachtwoordvelden zijn afgezet (v0.1.5).
      expect(find.text('Deze link is al gebruikt — vraag een nieuwe aan.'),
          findsOneWidget);
      expect(find.widgetWithText(AppTextField, 'Nieuw wachtwoord'), findsNothing);

      // v0.1.6: het token-veld staat onder de foutbalk en is bewerkbaar.
      final tokenField = find.widgetWithText(
          AppTextField, 'Reset-link of token uit de e-mail');
      expect(tokenField, findsOneWidget);
      final tokenTextField = tester.widget<TextField>(find.descendant(
          of: tokenField, matching: find.byType(TextField)));
      expect(tokenTextField.controller!.text, 'gebruikte-token');

      // Nieuwe (geldige) token invoeren + Enter → statuscheck slaagt en de
      // wachtwoordvelden re-openen — géén opnieuw aanvragen nodig.
      await tester.enterText(
          find.widgetWithText(AppTextField, 'Reset-link of token uit de e-mail'),
          'nieuwe-geldige-token');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();

      expect(find.text('Deze link is al gebruikt — vraag een nieuwe aan.'),
          findsNothing);
      expect(find.widgetWithText(AppTextField, 'Nieuw wachtwoord'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Wachtwoord resetten'), findsOneWidget);
      expect(confirmCalls, 0); // nog steeds géén confirm vóór invoer.
    });
  });
}
