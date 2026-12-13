// Profielscherm (API.md §3): geboortedatum (v0.1.12) + allergen-deselecteren
// + subtitle-voorbeelden in de kiesdialoog + e-mailwijziging via
// verificatie-flow (v0.1.13: read-only veld + [EmailChangeDialog]).
// Zelfde test-infra als widget_test.dart (MockClient als valse gateway).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/core/data/api_config.dart';
import 'package:frontend/core/data/app_theme.dart';
import 'package:frontend/core/data/token_backend.dart';
import 'package:frontend/core/data/token_store.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/app.dart';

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
    'birthDate': '1987-03-15',
    'allergens': [
      {'allergenId': 'gluten'},
      {'customText': 'Lactose-intolerantie'},
    ],
  };
}

Map<String, dynamic> _loginPayload() {
  return {
    'accessToken': 'access-1',
    'refreshToken': 'refresh-1',
    'user': _userJson(),
    'households': [
      {'householdId': 'h1', 'name': 'Het huishouden van Tony', 'role': 'OWNER', 'isCurrent': true},
    ],
  };
}

/// Masterlist (API.md §4): twee items, één met `examples` (subtitle).
final List<Map<String, dynamic>> _masterList = [
  {'id': 'gluten', 'name': 'Gluten', 'examples': ['Borrel', 'Tarwe', 'Rogge']},
  {'id': 'ei', 'name': 'Ei', 'examples': ['Kip', 'Gans']},
];

AuthService _buildAuth(http.Client client, TokenStore store) =>
    AuthService(ApiClient(client: client, store: store));

/// Login → instellingen → profielscherm.
Future<void> _openProfile(WidgetTester tester, http.Client client) async {
  // Test-surface als portret-smartphone (de default 800×600 is een
  // "kort" venster): dan past het volledige profielscherm erin en staan
  // geen knoppen onderin de lazy-viewport.
  addTearDown(tester.view.reset);
  tester.view.physicalSize = const Size(800, 1200);
  tester.view.devicePixelRatio = 1.0;
  await tester.pumpWidget(MyApp(auth: _buildAuth(client, TokenStore(InMemoryTokenBackend()))));
  await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
  await tester.enterText(find.byType(TextField).at(1), 'wachtwoord123');
  await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
  await tester.pumpAndSettle();

  await tester.scrollUntilVisible(find.text('Profiel bewerken'), 200);
  await tester.tap(find.widgetWithText(InkWell, 'Profiel bewerken'));
  await tester.pumpAndSettle();
  expect(find.text('Profiel'), findsOneWidget);
}

/// Body van de laatste `PATCH /auth/me`-call (of `null` als die er niet is).
Map<String, dynamic>? _lastPatchMeBody(List<http.Request> calls) {
  for (final r in calls.reversed) {
    if (r.method == 'PATCH' && r.url.path == '/auth/me') {
      return jsonDecode(r.body) as Map<String, dynamic>;
    }
  }
  return null;
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    ApiConfig.resetForTests();
    AppTheme.resetForTests();
  });

  tearDown(() {
    SharedPreferencesAsyncPlatform.instance = null;
    AppTheme.resetForTests();
  });

  http.Client _client(List<http.Request> calls) => MockClient((request) async {
        calls.add(request);
        final path = request.url.path;
        if (request.method == 'POST' && path == '/auth/login') {
          return _json(200, _loginPayload());
        }
        if (request.method == 'GET' && path == '/recipes/allergens') {
          return _json(200, _masterList);
        }
        if (request.method == 'PATCH' && path == '/auth/me') {
          return _json(200, {
            ..._userJson(),
            // Server-echo van de opgestuurde waarden.
            if (request.body.isNotEmpty)
              ...Map<String, dynamic>.from(jsonDecode(request.body)),
          });
        }
        // ── E-mailwijziging via verificatie (API.md §3, v0.1.13) ─────────
        // Aanhanger van de valse gateway: `algebruikt@...` → 409,
        // code `123456` → geldig (andere code → 404), token `ec-token-1`
        // → bevestiging ok (andere token → 409 al gebruikt).
        if (request.method == 'POST' && path == '/auth/me/email-change') {
          final body = request.body.isEmpty
              ? <String, dynamic>{}
              : Map<String, dynamic>.from(jsonDecode(request.body));
          if (body['newEmail'] == 'algebruikt@voorbeeld.be') {
            return _json(409, {
              'code': 'EMAIL_ALREADY_IN_USE',
              'message': 'Dit e-mailadres is al in gebruik.',
            });
          }
          return _json(202, {
            'message':
                'Verificatie-e-mail is verstuurd naar ${body['newEmail']}. '
                'Volg de instructies in die e-mail om de wijziging te '
                'bevestigen.',
          });
        }
        if (request.method == 'POST' && path == '/auth/email-change/verify-code') {
          final body =
              Map<String, dynamic>.from(jsonDecode(request.body));
          if (body['code'] != '123456') {
            return _json(404, {
              'code': 'NOT_FOUND',
              'message': 'Deze code is onbekend of hoort niet bij dit adres.',
            });
          }
          return _json(200, {'token': 'ec-token-1'});
        }
        if (request.method == 'POST' && path == '/auth/email-change/confirm') {
          final body =
              Map<String, dynamic>.from(jsonDecode(request.body));
          if (body['token'] != 'ec-token-1') {
            return _json(409, {
              'code': 'ALREADY_USED',
              'message': 'Deze link is al gebruikt.',
            });
          }
          // 204 No Content.
          return http.Response('', 204, headers: {'content-type': 'application/json'});
        }
        // Sessie-update na bevestiging: de user draait nu op het nieuwe adres.
        if (request.method == 'GET' && path == '/auth/me') {
          return _json(200, {
            ..._userJson(),
            'email': 'tony.nieuw@voorbeeld.be',
          });
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
      });

  testWidgets(
      'Profielscherm toont geboortedatum (dd/mm/jjjj) + allergenchips',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, _client(calls));

    expect(find.text('Geboortedatum'), findsOneWidget);
    expect(find.text('15/03/1987'), findsOneWidget);
    // Chips: masterlist-slug + eigen term.
    expect(find.text('gluten'), findsOneWidget);
    expect(find.text('Lactose-intolerantie'), findsOneWidget);
    // Pictogrammen in de chips: gluten = 🌾; eigen allergie = fallback-icoon.
    // (Gescopet: de 'Allergieën'-sectiekop gebruikt hetzelfde icoon.)
    final glutenChip = find.widgetWithText(Chip, 'gluten');
    expect(find.descendant(of: glutenChip, matching: find.text('🌾')),
        findsOneWidget);
    final lactoseChip = find.widgetWithText(Chip, 'Lactose-intolerantie');
    expect(
        find.descendant(
            of: lactoseChip, matching: find.byIcon(Icons.health_and_safety)),
        findsOneWidget);
  });

  testWidgets('Naam wijzigen → "Bewaren" wordt actief; save stuurt alleen name',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, _client(calls));

    // Zonder wijziging: button disabled ("Geen wijzigingen").
    expect(find.widgetWithText(FilledButton, 'Geen wijzigingen'),
        findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Bewaren'), findsNothing);

    // Typen in het naamveld (de controller meldt alleen aan het eigen
    // TextField) — de pagina moét herbouwen, anders blijft de button op
    // de oude diff staan.
    // Profielscherm: naam = veld 0, e-mail = veld 1.
    await tester.enterText(find.byType(TextField).at(0), 'Tony de Nieuwe');
    await tester.pump();

    final bewaren = find.widgetWithText(FilledButton, 'Bewaren');
    expect(bewaren, findsOneWidget);
    expect(tester.widget<FilledButton>(bewaren).onPressed, isNotNull);

    await tester.tap(bewaren);
    await tester.pumpAndSettle();

    final body = _lastPatchMeBody(calls);
    expect(body, isNotNull);
    expect(body!['name'], 'Tony de Nieuwe');
    // Enkel de naam — de overige velden ongewijzigd, dus afwezig.
    expect(body.containsKey('email'), isFalse);
    expect(body.containsKey('birthDate'), isFalse);
    expect(body.containsKey('allergens'), isFalse);
  });

  testWidgets(
      'E-mail is read-only; een "gewijzigd" e-mailveld activeert géén "Bewaren"',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, _client(calls));

    // E-mailveld is read-only (v0.1.13: wijziging uitsluitend via de
    // verificatie-flow).
    final emailField = find.widgetWithText(AppTextField, 'E-mail');
    expect(tester.widget<AppTextField>(emailField).readOnly, isTrue);

    // Zelfs tekst in het veld mag "Bewaren" níét activeren: e-mail hoort
    // niet meer bij PATCH /auth/me.
    await tester.enterText(emailField, 'anders@voorbeeld.be');
    await tester.pump();
    expect(find.widgetWithText(FilledButton, 'Geen wijzigingen'),
        findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Bewaren'), findsNothing);
    expect(_lastPatchMeBody(calls), isNull);
  });

  testWidgets('Dialoog: ongeldig nieuw adres → fout, géén aanvraag-call',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, _client(calls));

    await tester.tap(find.widgetWithText(TextButton, 'Wijzigen'));
    await tester.pumpAndSettle();

    // Stap 0: context met het huidige adres + veld voor het nieuwe adres.
    expect(find.textContaining('Jouw account staat nu op tonyl@voorbeeld.be.'),
        findsOneWidget);
    expect(find.widgetWithText(AppTextField, 'Nieuw e-mailadres'),
        findsOneWidget);

    await tester.enterText(
        find.widgetWithText(AppTextField, 'Nieuw e-mailadres'), 'geen-adres');
    await tester.pump();
    await tester.tap(
        find.widgetWithText(FilledButton, 'Verificatie-e-mail versturen'));
    await tester.pumpAndSettle();

    expect(find.text('Voer een geldig e-mailadres in.'), findsOneWidget);
    // Géén aanvraag naar de server.
    expect(calls.where((r) => r.url.path == '/auth/me/email-change'), isEmpty);
  });

  testWidgets('Dialoog: adres al in gebruik (409) → Nederlandse fout, géén code-stap',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, _client(calls));

    await tester.tap(find.widgetWithText(TextButton, 'Wijzigen'));
    await tester.pumpAndSettle();

    await tester.enterText(
        find.widgetWithText(AppTextField, 'Nieuw e-mailadres'),
        'algebruikt@voorbeeld.be');
    await tester.pump();
    await tester.tap(
        find.widgetWithText(FilledButton, 'Verificatie-e-mail versturen'));
    await tester.pumpAndSettle();

    // Nederlandse 409-melding uit de server, direct in de dialoog.
    expect(find.text('Dit e-mailadres is al in gebruik.'), findsOneWidget);
    // Nog steeds in stap 0: géén code-veld.
    expect(find.widgetWithText(AppTextField, '6-cijferige code'), findsNothing);
  });

  testWidgets('Dialoog: onjuiste code (404) → fout in stap 1; terug naar adres mogelijk',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, _client(calls));

    await tester.tap(find.widgetWithText(TextButton, 'Wijzigen'));
    await tester.pumpAndSettle();

    // Stap 0 → 1: aanvraag slagt (vrij adres) → server-melding + code-veld.
    await tester.enterText(
        find.widgetWithText(AppTextField, 'Nieuw e-mailadres'),
        'tony.nieuw@voorbeeld.be');
    await tester.pump();
    await tester.tap(
        find.widgetWithText(FilledButton, 'Verificatie-e-mail versturen'));
    await tester.pumpAndSettle();
    final codeField = find.widgetWithText(AppTextField, '6-cijferige code');
    expect(codeField, findsOneWidget);

    // Te korte code → lokale validatie (géén call).
    await tester.enterText(codeField, '123');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Verifiëren en wijzigen'));
    await tester.pumpAndSettle();
    expect(find.text('Vul de 6-cijferige code uit de e-mail in.'), findsOneWidget);

    // Onjuiste code → 404 uit de server (Nederlandse melding in de dialoog).
    await tester.enterText(codeField, '999999');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Verifiëren en wijzigen'));
    await tester.pumpAndSettle();
    expect(
        find.text('Deze code is onbekend of hoort niet bij dit adres.'),
        findsOneWidget);

    // Terug naar stap 0 ("Ander adres / opnieuw versturen").
    await tester.tap(
        find.widgetWithText(TextButton, 'Ander adres / opnieuw versturen'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppTextField, 'Nieuw e-mailadres'),
        findsOneWidget);
  });

  testWidgets(
      'Dialoog: succesvolle flow — aanvraag → code → bevestiging; e-mail bijgewerkt',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, _client(calls));

    await tester.tap(find.widgetWithText(TextButton, 'Wijzigen'));
    await tester.pumpAndSettle();

    // Stap 0: nieuw adres aanvragen.
    await tester.enterText(
        find.widgetWithText(AppTextField, 'Nieuw e-mailadres'),
        'tony.nieuw@voorbeeld.be');
    await tester.pump();
    await tester.tap(
        find.widgetWithText(FilledButton, 'Verificatie-e-mail versturen'));
    await tester.pumpAndSettle();

    // Stap 1: server-melding over het aanvraag-adres + code-veld.
    expect(find.textContaining(
        'Verificatie-e-mail is verstuurd naar tony.nieuw@voorbeeld.be.'),
        findsOneWidget);

    // Stap 1: code uit de e-mail invoeren + verifiëren/bevestigen.
    await tester.enterText(
        find.widgetWithText(AppTextField, '6-cijferige code'), '123456');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Verifiëren en wijzigen'));
    await tester.pumpAndSettle();

    // Dialoog gesloten; bevestiging geslaagd → snackbar + het read-only
    // veld toont het nieuwe adres (sessie is bijgewerkt door confirmEmailChange).
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('E-mailadres gewijzigd.'), findsWidgets);
    expect(find.text('tony.nieuw@voorbeeld.be'), findsOneWidget);

    // Volgorde van de calls: aanvraag (auth'd) → code-check → bevestiging
    // → sessie-update (GET /auth/me).
    final paths = calls.map((r) => '${r.method} ${r.url.path}').toList();
    final iRequest = paths.indexOf('POST /auth/me/email-change');
    final iVerify = paths.indexOf('POST /auth/email-change/verify-code');
    final iConfirm = paths.indexOf('POST /auth/email-change/confirm');
    final iMe = paths.lastIndexOf('GET /auth/me');
    expect(iRequest, isNonNegative);
    expect(iVerify, greaterThan(iRequest));
    expect(iConfirm, greaterThan(iVerify));
    expect(iMe, greaterThan(iConfirm));

    // Body's: nieuw adres + code + gemitte token.
    final requestCall = calls.firstWhere((r) => r.url.path == '/auth/me/email-change');
    expect(jsonDecode(requestCall.body)['newEmail'], 'tony.nieuw@voorbeeld.be');
    final verifyCall =
        calls.firstWhere((r) => r.url.path == '/auth/email-change/verify-code');
    expect(jsonDecode(verifyCall.body)['newEmail'], 'tony.nieuw@voorbeeld.be');
    expect(jsonDecode(verifyCall.body)['code'], '123456');
    final confirmCall =
        calls.firstWhere((r) => r.url.path == '/auth/email-change/confirm');
    expect(jsonDecode(confirmCall.body)['token'], 'ec-token-1');

    // En géén PATCH /auth/me met een e-mail (die tak bestaat niet meer).
    final patch = _lastPatchMeBody(calls);
    if (patch != null) {
      expect(patch.containsKey('email'), isFalse);
    }
  });

  testWidgets('Kiesdialoog: voorbeelden staan als subtitle onder de naam',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, _client(calls));

    await tester.tap(find.widgetWithText(OutlinedButton, 'Allergenen beheren'));
    await tester.pumpAndSettle();

    // Naam + subtitle-voorbeelden (geen long-press-tooltip meer).
    expect(find.text('Gluten'), findsOneWidget);
    expect(find.text('Borrel, Tarwe, Rogge'), findsOneWidget);
    expect(find.text('Ei'), findsOneWidget);
    // Eigen allergieën staan ook in de dialoog (eigen sectie + rij).
    final dialog = find.byType(AlertDialog);
    expect(
        find.descendant(
            of: dialog, matching: find.text('Mijn eigen allergieën')),
        findsOneWidget);
    expect(
        find.descendant(
            of: dialog, matching: find.text('Lactose-intolerantie')),
        findsOneWidget);
    // Pictogram per rij (in de dialoog): 'gluten' = 🌾; 'ei' én de eigen
    // allergie zijn géén EU-14-slug → fallback-icoon (2×). (Gescopet op
    // de dialoog: de chip op het scherm erachter heeft ook een pictogram.)
    expect(find.descendant(of: dialog, matching: find.text('🌾')),
        findsOneWidget);
    expect(
        find.descendant(
            of: dialog, matching: find.byIcon(Icons.health_and_safety)),
        findsNWidgets(2));
  });

  testWidgets('Kiesdialoog: afvinken (deselecteren) + Klaar = nieuwe selectie',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, _client(calls));

    await tester.tap(find.widgetWithText(OutlinedButton, 'Allergenen beheren'));
    await tester.pumpAndSettle();

    // 'Gluten' is al geselecteerd (check) — afvinken haalt hem weg.
    await tester.tap(find.text('Gluten'));
    await tester.pump();
    // 'Klaar' nu actief (selectie != profiel).
    final klaar = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Klaar'));
    expect(klaar.onPressed, isNotNull);

    await tester.tap(find.widgetWithText(FilledButton, 'Klaar'));
    await tester.pumpAndSettle();

    // De master-chip is weg, de eigen term blijft (die kun je alleen via de
    // chip verwijderen).
    expect(find.text('gluten'), findsNothing);
    expect(find.text('Lactose-intolerantie'), findsOneWidget);

    // Bewaren (vaste onderbalk) stuurt alleen de gewijzigde lijst
    // (name/email/birthDate ongewijzigd).
    await tester.tap(find.widgetWithText(FilledButton, 'Bewaren'));
    await tester.pumpAndSettle();

    final body = _lastPatchMeBody(calls);
    expect(body, isNotNull);
    expect(body!.containsKey('name'), isFalse);
    expect(body.containsKey('email'), isFalse);
    expect(body.containsKey('birthDate'), isFalse);
    expect(body['allergens'], hasLength(1));
    expect(body['allergens'],
        [{'customText': 'Lactose-intolerantie'}]);
  });

  testWidgets(
      'Kiesdialoog: eigen allergie afvinken → Klaar verwijdert; save stuurt rest',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, _client(calls));

    await tester.tap(find.widgetWithText(OutlinedButton, 'Allergenen beheren'));
    await tester.pumpAndSettle();

    // De eigen allergie staat in de dialoog (rij, al geselecteerd) —
    // een tap deactiveert hem.
    final lactoseRow = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(ListTile, 'Lactose-intolerantie'));
    expect(lactoseRow, findsOneWidget);
    await tester.tap(lactoseRow);
    await tester.pump();

    // 'Klaar' nu actief (selectie != profiel).
    final klaar = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Klaar'));
    expect(klaar.onPressed, isNotNull);

    await tester.tap(find.widgetWithText(FilledButton, 'Klaar'));
    await tester.pumpAndSettle();

    // Master-chip blijft; de eigen allergie is uit het profiel gehaald.
    expect(find.text('gluten'), findsOneWidget);
    expect(find.text('Lactose-intolerantie'), findsNothing);

    // Bewaren stuurt alleen de resterende lijst.
    await tester.tap(find.widgetWithText(FilledButton, 'Bewaren'));
    await tester.pumpAndSettle();

    final body = _lastPatchMeBody(calls);
    expect(body, isNotNull);
    expect(body!['allergens'], hasLength(1));
    expect(body['allergens'], [{'allergenId': 'gluten'}]);
  });

  testWidgets(
      'Kiesdialoog: Klaar is disabled zonder wijziging; Annuleren wijzigt niets',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, _client(calls));

    await tester.tap(find.widgetWithText(OutlinedButton, 'Allergenen beheren'));
    await tester.pumpAndSettle();

    // Nog niets aangeklikt → 'Klaar' disabled.
    var klaar = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Klaar'));
    expect(klaar.onPressed, isNull);

    // Toe- en weer-afvinken = terug bij het originele profiel → nog steeds disabled.
    await tester.tap(find.text('Ei'));
    await tester.pump();
    await tester.tap(find.text('Ei'));
    await tester.pump();
    klaar = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Klaar'));
    expect(klaar.onPressed, isNull);

    // Annuleren → profiel ongewijzigd (beide chips er nog).
    await tester.tap(find.widgetWithText(TextButton, 'Annuleren'));
    await tester.pumpAndSettle();
    expect(find.text('gluten'), findsOneWidget);
    expect(find.text('Lactose-intolerantie'), findsOneWidget);
    expect(_lastPatchMeBody(calls), isNull);
  });

  testWidgets('Wissen leegt de geboortedatum; save stuurt birthDate: ""',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, _client(calls));

    expect(find.text('15/03/1987'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Wissen'));
    await tester.pump();
    // Veld leeg (hint 'dd/mm/jjjj' zichtbaar).
    expect(find.text('15/03/1987'), findsNothing);
    expect(find.text('dd/mm/jjjj'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Bewaren'));
    await tester.pumpAndSettle();

    final body = _lastPatchMeBody(calls);
    expect(body, isNotNull);
    expect(body!['birthDate'], '');
    expect(body.containsKey('name'), isFalse);
    expect(body.containsKey('allergens'), isFalse);
  });

  testWidgets('Datepicker: nieuwe datum kiezen → save stuurt ISO-datum',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, _client(calls));

    // Tap op het (read-only) veld opent de datepicker.
    await tester.tap(find.text('Geboortedatum'));
    await tester.pumpAndSettle();
    expect(find.text('Kies de geboortedatum'), findsOneWidget);

    // Dag 20 kiezen (zelfde maand/jaar als 15/03/1987) → 20/03/1987.
    // De Material-3 datepicker gebruikt geen TextButtons — de dag/OK zijn
    // gewoon tekst in een tile → op de tekst tapen.
    await tester.tap(find.text('20'));
    await tester.pump();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(find.text('20/03/1987'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Bewaren'));
    await tester.pumpAndSettle();

    final body = _lastPatchMeBody(calls);
    expect(body, isNotNull);
    expect(body!['birthDate'], '1987-03-20');
    expect(body.containsKey('allergens'), isFalse);
  });
}
