import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'package:frontend/data/api_client.dart';
import 'package:frontend/data/api_config.dart';
import 'package:frontend/data/app_theme.dart';
import 'package:frontend/data/token_backend.dart';
import 'package:frontend/data/token_store.dart';
import 'package:frontend/main.dart';
import 'package:frontend/pages/login_page.dart';
import 'package:frontend/services/auth_service.dart';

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
    expect(find.text('Huis B'), findsOneWidget);
    expect(find.text('actief'), findsOneWidget);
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
}
