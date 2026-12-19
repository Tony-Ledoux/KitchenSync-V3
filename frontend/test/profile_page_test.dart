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
import 'package:frontend/core/data/onboarding_prefs.dart';
import 'package:frontend/core/data/token_backend.dart';
import 'package:frontend/core/data/token_store.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/core/widgets/app_avatar.dart';
import 'package:frontend/features/files/services/file_service.dart';
import 'package:frontend/features/settings/pages/profile_page.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';
import 'package:frontend/features/settings/widgets/allergen_picker_dialog.dart';
import 'package:frontend/features/settings/widgets/avatar_picker_sheet.dart';
import 'package:frontend/features/settings/widgets/product_picker_sheet.dart';
import 'package:frontend/app.dart';

import 'test_helpers.dart';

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
    // Allergenen = masterlist-ids (API v0.1.14); 'ei' is géén EU-14-slug
    // in [AllergenIcon] → toont het fallback-icoon (zoals in productie).
    'allergens': ['gluten', 'ei'],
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

// ── Productcatalogus (API.md §4, v0.1.16) ─────────────────────────────
/// Globale producten (de profiel-picker mag alleen deze selecteren):
/// 3 noemens + 40 vulproducts (sorteervolgorde = Aardappelen, Kaas,
/// Rijst, Vulproduct 1, 10, …, 40, … — index 40 = `Vulproduct 40`,
/// dus op **pagina 1** bij size 25; ideaal voor de paginatie-test).
final List<Map<String, dynamic>> _catalogGlobal = [
  {'id': 'p-rijst', 'global': true, 'name': 'Rijst', 'category': 'granen', 'photoRef': null},
  {'id': 'p-aardappel', 'global': true, 'name': 'Aardappelen', 'category': 'groente', 'photoRef': null},
  {'id': 'p-kaas', 'global': true, 'name': 'Kaas', 'category': 'zuivel', 'photoRef': null},
  ...List.generate(40, (i) => {
        'id': 'p-pad${i + 1}',
        'global': true,
        'name': 'Vulproduct ${i + 1}',
        'category': 'groente',
        'photoRef': null,
      }),
];

/// Eigen huishoud-product: mag in `GET /recipes/products` zonder scope
/// voorkomen, maar **niet** in de profiel-picker (`scope=global`).
final List<Map<String, dynamic>> _catalogHousehold = [
  {'id': 'p-eigen', 'global': false, 'name': 'Eigen mozzarella', 'category': 'zuivel', 'photoRef': null},
];

/// Categorie-masterlist voor de filter-chips.
final List<Map<String, dynamic>> _catalogCategories = [
  {'id': 'groente', 'name': 'Groenten & groente'},
  {'id': 'granen', 'name': 'Granen'},
  {'id': 'zuivel', 'name': 'Zuivel'},
];

/// Simuleert de server-side `GET /recipes/products`-logica:
/// `scope` (global/household/allebei), `search` (case-insensitieve
/// naam-match), `category` en `page`/`size`-paginatie — hetzelfde
/// contract als de recipe-service, inclusief `totalElements`/`totalPages`.
http.Response _productsResponse(http.Request request) {
  final q = request.url.queryParameters;
  final scope = q['scope'];
  var items = <Map<String, dynamic>>[
    if (scope != 'household') ..._catalogGlobal,
    if (scope != 'global') ..._catalogHousehold,
  ];
  final search = (q['search'] ?? '').trim().toLowerCase();
  if (search.isNotEmpty) {
    items = items
        .where((p) => (p['name'] as String).toLowerCase().contains(search))
        .toList();
  }
  final category = q['category'];
  if (category != null && category.isNotEmpty) {
    items = items.where((p) => p['category'] == category).toList();
  }
  items.sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));
  final page = int.tryParse(q['page'] ?? '0') ?? 0;
  final size = int.tryParse(q['size'] ?? '20') ?? 20;
  final total = items.length;
  final start = page * size;
  final end = start + size > total ? total : start + size;
  return _json(200, {
    'content': start >= total ? <Map<String, dynamic>>[] : items.sublist(start, end),
    'totalElements': total,
    'totalPages': size > 0 ? (total / size).ceil() : 0,
    'page': page,
    'size': size,
  });
}

AuthService _buildAuth(http.Client client, TokenStore store) =>
    AuthService(ApiClient(client: client, store: store));

/// Login → instellingen → profielscherm. [userJson] = het profiel dat de
/// valse login retourneert (default: [_userJson]); [gatewayHandler] = een
/// aangepaste valse-gateway-handler (default: [_mockGateway]).
Future<void> _openProfile(
  WidgetTester tester,
  List<http.Request> calls, {
  Map<String, dynamic>? userJson,
  Future<http.Response> Function(http.Request request)? gatewayHandler,
}) async {
  // Test-surface als portret-smartphone (de default 800×600 is een
  // "kort" venster): dan past het volledige profielscherm erin en staan
  // geen knoppen onderin de lazy-viewport.
  addTearDown(tester.view.reset);
  tester.view.physicalSize = const Size(800, 1200);
  tester.view.devicePixelRatio = 1.0;
  final user = userJson ?? _userJson();
  final handle = gatewayHandler ?? _mockGateway(calls);
  final gateway = MockClient((request) async {
    // Login-interceptie: dezelfde payload, maar met [userJson] als user
    // (de rest van de flow — allergenen, producten, patch — gaat door
    // naar de meegegeven valse gateway, inclusief de calls-log).
    if (request.method == 'POST' && request.url.path == '/auth/login') {
      calls.add(request);
      return _json(200, {..._loginPayload(), 'user': user});
    }
    // Handler rechtstreeks aanroepen, **niet** `client.send(request)`:
    // MockClient `finalize`-t het request-object bij elke send en een
    // request mag maar één keer gefinaliseerd worden (StateError bij
    // dubbele finalize).
    return handle(request);
  });
  await tester.pumpWidget(MyApp(auth: _buildAuth(gateway, TokenStore(InMemoryTokenBackend()))));
  await tester.enterText(find.byType(TextField).at(0), 'tonyl@voorbeeld.be');
  await tester.enterText(find.byType(TextField).at(1), 'wachtwoord123');
  await tester.tap(find.widgetWithText(FilledButton, 'Inloggen'));
  await tester.pumpAndSettle();

  // Instellingen openen via het hamburgermenu (v0.1.17).
  await tapMenuItem(tester, 'Instellingen');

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

/// Valse gateway voor de (app-flow) tests: login, allergen-masterlist,
/// `PATCH /auth/me` (echo) + de e-mailwijzigings-flow (v0.1.13).
///
/// Leverd een **handler-functie** (geen `MockClient`) op, zodat de test-flow
/// de handler rechtstreeks kan aanroepen. `MockClient.send()` roept
/// `request.finalize()` aan en een request mag maar één keer gefinaliseerd
/// worden — een nested `client.send(request)` gooit daarom een `StateError`.
Future<http.Response> Function(http.Request request) _mockGateway(
        List<http.Request> calls) =>
    (request) async {
      calls.add(request);
      final path = request.url.path;
      if (request.method == 'POST' && path == '/auth/login') {
        return _json(200, _loginPayload());
      }
      if (request.method == 'GET' && path == '/recipes/allergens') {
        return _json(200, _masterList);
      }
      // Productcatalogus (v0.1.16): de profielpagina haalt bij het
      // openen de chip-namen op, de picker laadt live met search/page.
      if (request.method == 'GET' && path == '/recipes/products') {
        return _productsResponse(request);
      }
      if (request.method == 'GET' && path == '/recipes/product-categories') {
        return _json(200, _catalogCategories);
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
        return http.Response('', 204,
            headers: {'content-type': 'application/json'});
      }
      // Sessie-update na bevestiging: de user draait nu op het nieuwe adres.
      if (request.method == 'GET' && path == '/auth/me') {
        return _json(200, {
          ..._userJson(),
          'email': 'tony.nieuw@voorbeeld.be',
        });
      }
      // Account verwijderen (API.md §3, v0.1.20): 204 No Content.
      if (request.method == 'DELETE' && path == '/auth/account') {
        return http.Response('', 204,
            headers: {'content-type': 'application/json'});
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Niet gevonden.'});
    };

// ── Avatar-testinfra (API.md §7) ─────────────────────────────────────
// De avatar-tests pompen de profielpagina **direct** (niet via MyApp)
// met een valse avatar-picker: de product-flow gebruikt [ImagePicker]
// (platform-plugin, niet beschikbaar in unit-tests); de injecteerbare
// `pickAvatar` houdt de flow (validatie → upload → patchMe → sessie)
// toch volledig testbaar.

/// Geldige 1×1 transparante PNG: [AppAvatar] renderde de bytes via
/// [MemoryImage], dus de test-afbeelding moet **decodeerbaar** zijn
/// (een JPEG-magic-number-only payload gooit een codec-exception in de
/// testomgeving). PNG mag ook: [FileService.validateAvatarBytes]
/// accepteert JPG én PNG.
const List<int> _kAvatarPng = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89,
  0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54,
  0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, 0x05,
  0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4,
  0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44,
  0xAE, 0x42, 0x60, 0x82,
];

/// Valse gateway voor de avatar-flow: `POST /files` (upload),
/// `PATCH /auth/me` (echo), `DELETE`/`GET /files/{path…}`.
/// Handler-functie (zie [mockGateway] waarom geen `MockClient`).
Future<http.Response> Function(http.Request request) _avatarClient(
        List<http.Request> calls) =>
    (http.Request request) async {
      calls.add(request);
      final path = request.url.path;
      // De profielpagina haalt bij het openen de allergen-masterlist op
      // voor de chip-namen (id → naam).
      if (request.method == 'GET' && path == '/recipes/allergens') {
        return _json(200, _masterList);
      }
      if (request.method == 'GET' && path == '/recipes/products') {
        return _productsResponse(request);
      }
      if (request.method == 'GET' && path == '/recipes/product-categories') {
        return _json(200, _catalogCategories);
      }
      if (request.method == 'POST' && path == '/files') {
        // De multipart-body bevat de form-velden + de file-part.
        final body = utf8.decode(request.bodyBytes, allowMalformed: true);
        if (!body.contains('name="scope"') || !body.contains('avatars')) {
          return _json(400, {
            'code': 'VALIDATION_ERROR',
            'message': 'Scope ontbreekt.',
          });
        }
        if (!body.contains('name="file"')) {
          return _json(400, {
            'code': 'VALIDATION_ERROR',
            'message': 'Bestand ontbreekt.',
          });
        }
        return _json(201, {'ref': 'files/h1/avatars/uuid-1.jpg'});
      }
      if (request.method == 'PATCH' && path == '/auth/me') {
        final body = request.body.isEmpty
            ? <String, dynamic>{}
            : Map<String, dynamic>.from(jsonDecode(request.body));
        return _json(200, {..._userJson(), ...body});
      }
      if (request.method == 'DELETE' && path.startsWith('/files/')) {
        return http.Response('', 204,
            headers: {'content-type': 'application/json'});
      }
      if (request.method == 'GET' && path.startsWith('/files/')) {
        // Binaire "afbeelding" (geldige 1×1-PNG) voor AppAvatar.
        return http.Response.bytes(_kAvatarPng, 200,
            headers: {'content-type': 'image/png'});
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
    };

/// Directe profielpagina (zonder login-flow) met fake gateway.
/// [handler] = de valse-gateway-handler (zie [avatarClient]); wordt hier
/// in een `MockClient` gewikkeld — er is géén nested-`send`, dus
/// double-finalize kan hier niet optreden.
Future<void> openProfileDirect(
  WidgetTester tester,
  Future<http.Response> Function(http.Request request) handler, {
  User? user,
  Future<List<int>?> Function(AvatarSource) pickAvatar = _pickAvatarCancelled,
}) async {
  final auth = _buildAuth(MockClient(handler), TokenStore(InMemoryTokenBackend()));
  // Sessie vooraf vullen — de pagina zelf logt niet in.
  auth.session.apply(LoginResult(
    user: user ?? User.fromJson(_userJson()),
    households: const [
      Household(
          id: 'h1',
          name: 'Het huishouden van Tony',
          role: HouseholdRole.owner,
          isCurrent: true),
    ],
  ));
  final files = FileService(auth.api);
  // Twee routes (productgetrouw): in de app wordt de profielpagina als
  // route ge-*push*d, en de avatar-flow eindigt met `Navigator.pop()`
  // terug naar het instellingensscherm — met daarachter de snackbar.
  // Met één route (oude opzet) zou die pop het hele boomwerk weghalen.
  await tester.pumpWidget(MaterialApp(
    initialRoute: '/profiel',
    routes: {
      '/': (context) =>
          const Scaffold(body: Center(child: Text('Instellingen'))),
      '/profiel': (context) => ProfilePage(
            auth: auth,
            user: auth.session.result!.user,
            allergens: AllergenMasterService(auth.api),
            products: ProductCatalogService(auth.api),
            files: files,
            pickAvatar: pickAvatar,
          ),
    },
  ));
  await tester.pumpAndSettle();
}

/// Galerij/camera → geldige kleine PNG (decodeerbaar door [MemoryImage]).
Future<List<int>?> _pickAvatarPng(AvatarSource source) async => _kAvatarPng;

/// Annuleren (geen afbeelding gekozen).
Future<List<int>?> _pickAvatarCancelled(AvatarSource source) async => null;

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    ApiConfig.resetForTests();
    AppTheme.resetForTests();
    // Deze suite test de bestaande-user-flow (profiel via het menu),
    // dus de onboarding-flow (v0.1.36) moet deze account als voltooid zien.
    OnboardingPrefs.setCompleteAllForTests(true);
  });

  tearDown(() {
    SharedPreferencesAsyncPlatform.instance = null;
    AppTheme.resetForTests();
    OnboardingPrefs.setCompleteAllForTests(false);
  });

  testWidgets(
      'Profielscherm toont geboortedatum (dd/mm/jjjj) + allergenchips',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, calls);

    expect(find.text('Geboortedatum'), findsOneWidget);
    expect(find.text('15/03/1987'), findsOneWidget);
    // Chips: naam uit de masterlist (id → naam); onbekende id toont de slug.
    expect(find.text('Gluten'), findsOneWidget);
    expect(find.text('Ei'), findsOneWidget);
    // Pictogrammen in de chips: 'gluten' = 🌾; 'ei' is géén EU-14-slug →
    // fallback-icoon. (Gescopet: de 'Allergieën'-sectiekop gebruikt
    // hetzelfde icoon.)
    final glutenChip = find.widgetWithText(Chip, 'Gluten');
    expect(find.descendant(of: glutenChip, matching: find.text('🌾')),
        findsOneWidget);
    final eiChip = find.widgetWithText(Chip, 'Ei');
    expect(
        find.descendant(
            of: eiChip, matching: find.byIcon(Icons.health_and_safety)),
        findsOneWidget);
  });

  testWidgets('Naam wijzigen → "Bewaren" wordt actief; save stuurt alleen name',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, calls);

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
    await _openProfile(tester, calls);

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
    await _openProfile(tester, calls);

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
    await _openProfile(tester, calls);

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
    await _openProfile(tester, calls);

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
    await _openProfile(tester, calls);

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
    await _openProfile(tester, calls);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Allergenen beheren'));
    await tester.pumpAndSettle();

    // Naam + subtitle-voorbeelden (geen long-press-tooltip meer).
    // (Gescopet op de dialoog: de chips op het scherm erachter tonen
    // dezelfde namen.)
    final dialog = find.byType(AllergenPickerDialog);
    expect(
        find.descendant(of: dialog, matching: find.text('Gluten')),
        findsOneWidget);
    expect(
        find.descendant(of: dialog, matching: find.text('Borrel, Tarwe, Rogge')),
        findsOneWidget);
    expect(
        find.descendant(of: dialog, matching: find.text('Ei')),
        findsOneWidget);
    // Pictogram per rij (in de dialoog): 'gluten' = 🌾; 'ei' is géén
    // EU-14-slug → fallback-icoon.
    expect(
        find.descendant(of: dialog, matching: find.text('🌾')),
        findsOneWidget);
    expect(
        find.descendant(
            of: dialog, matching: find.byIcon(Icons.health_and_safety)),
        findsOneWidget);
  });

  testWidgets(
      'Filter: leeg veld toont alles; typen filtert live; leegmaken toont alles weer',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, calls);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Allergenen beheren'));
    await tester.pumpAndSettle();

    final dialog = find.byType(AllergenPickerDialog);
    final search = find.widgetWithText(AppTextField, 'Zoeken in de lijst');

    // Leeg filterveld = géén filter: de volledige masterlist.
    expect(find.descendant(of: dialog, matching: find.text('Gluten')),
        findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('Ei')), findsOneWidget);

    // Typen filtert live (per toetsdruk).
    await tester.enterText(search, 'glu');
    await tester.pump();
    expect(find.descendant(of: dialog, matching: find.text('Gluten')),
        findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('Ei')), findsNothing);

    // Géén match → expliciete melding (géén lege lijst zonder uitleg).
    await tester.enterText(search, 'zzz');
    await tester.pump();
    expect(find.descendant(
        of: dialog,
        matching: find.text('Geen allergenen gevonden op "zzz".')),
        findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('Gluten')),
        findsNothing);

    // Leegmaken → alles terug (leeg filterveld = alles tonen).
    await tester.enterText(search, '');
    await tester.pump();
    expect(find.descendant(of: dialog, matching: find.text('Gluten')),
        findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.text('Ei')), findsOneWidget);
  });

  testWidgets(
      'Keyboard: sheet staat BOVEN de keyboard (viewInsets), hoogte uit het zichtbare viewport',
      (tester) async {
    // Portret-smartphone (zelfde conventie als de overige profieltests).
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1.0;
    const keyboard = 300.0;

    final api = ApiClient(
        client: MockClient((request) async {
      if (request.method == 'GET' && request.url.path == '/recipes/allergens') {
        return _json(200, _masterList);
      }
      return http.Response('unexpected ${request.url.path}', 404);
    }),
        store: TokenStore(InMemoryTokenBackend()));

    /// De picker rechtstreeks onderaan het scherm — zoals
    /// `showModalBottomSheet` hem positioneert (bottom-pinned, géén
    /// Scaffold eromheen: de sheet-content zit in de route zelf).
    /// [keyboard] simuleert wat het framework rapporteert met de
    /// toetsenbord open: `MediaQuery.size` = volledig scherm én
    /// `viewInsets.bottom` = keyboard-hoogte (edge-to-edge, Android).
    /// NB: géén `Scaffold` in deze tree — die zou (resizeToAvoidBottomInset)
    /// de insets zelf van het body halen en zo de productie-situatie
    /// vervalsen.
    Widget buildSheet({EdgeInsets keyboard = EdgeInsets.zero}) =>
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(800, 1200),
              viewInsets: keyboard,
            ),
            child: Material(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: AllergenPickerDialog(
                  service: AllergenMasterService(api),
                  selected: ['gluten'],
                ),
              ),
            ),
          ),
        );

    const screenH = 1200.0;

    /// De sheet-box: de SizedBox met precies de berekende sheet-hoogte
    /// (de overige SizedBoxen in de tree zijn spacers met 4/8/12 px).
    Finder sheetFinder(double height) =>
        find.byWidgetPredicate((w) => w is SizedBox && w.height == height);

    // 1) Keyboard open (`viewInsets.bottom` = 300).
    await tester.pumpWidget(buildSheet(keyboard: const EdgeInsets.only(bottom: keyboard)));
    await tester.pumpAndSettle();

    // Keyboard open → 75% van het zichtbare viewport (i.p.v. 55% dicht).
    final expectedHeight =
        ((screenH - keyboard) * 0.75).clamp(320.0, 900.0);
    final openSheet = sheetFinder(expectedHeight);
    expect(openSheet, findsOneWidget);

    // Onderkant van de sheet = precies de keyboard-hoogte boven de
    // onderkant van het scherm — dus NIET achter de toetsen. De hoogte
    // is afgeleid van het ZICHTBARE viewport (venster minus keyboard),
    // niet van het volledige scherm.
    expect(tester.getBottomLeft(openSheet).dy,
        moreOrLessEquals(screenH - keyboard, epsilon: 1.0));

    // 2) Keyboard weer dicht (viewInsets = 0): sheet gaat terug naar de
    // onderkant, en de hoogte is dan 55% van het volledige scherm.
    await tester.pumpWidget(buildSheet());
    await tester.pumpAndSettle();
    final closedHeight = (screenH * 0.55).clamp(320.0, 900.0);
    final closedSheet = sheetFinder(closedHeight);
    expect(closedSheet, findsOneWidget);
    expect(tester.getBottomLeft(closedSheet).dy,
        moreOrLessEquals(screenH, epsilon: 1.0));
  });

  testWidgets('Kiesdialoog: afvinken (deselecteren) + Klaar = nieuwe selectie',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, calls);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Allergenen beheren'));
    await tester.pumpAndSettle();

    // 'Gluten' is al geselecteerd (check) — afvinken haalt hem weg.
    // (Gescopet op de dialoog: de chip op het scherm erachter toont
    // dezelfde naam.)
    final dialog = find.byType(AllergenPickerDialog);
    await tester.tap(
        find.descendant(of: dialog, matching: find.text('Gluten')));
    await tester.pump();
    // 'Klaar' nu actief (selectie != profiel).
    final klaar = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Klaar'));
    expect(klaar.onPressed, isNotNull);

    await tester.tap(find.widgetWithText(FilledButton, 'Klaar'));
    await tester.pumpAndSettle();

    // De 'Gluten'-chip is weg, 'Ei' blijft.
    expect(find.text('Gluten'), findsNothing);
    expect(find.text('Ei'), findsOneWidget);

    // Bewaren (vaste onderbalk) stuurt alleen de gewijzigde lijst
    // (name/email/birthDate ongewijzigd) — als eenvoudige id-lijst.
    await tester.tap(find.widgetWithText(FilledButton, 'Bewaren'));
    await tester.pumpAndSettle();

    final body = _lastPatchMeBody(calls);
    expect(body, isNotNull);
    expect(body!.containsKey('name'), isFalse);
    expect(body.containsKey('email'), isFalse);
    expect(body.containsKey('birthDate'), isFalse);
    expect(body['allergens'], hasLength(1));
    expect(body['allergens'], ['ei']);
  });

  testWidgets(
      'Kiesdialoog: allergeen afvinken → Klaar verwijdert; save stuurt rest',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, calls);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Allergenen beheren'));
    await tester.pumpAndSettle();

    // 'Ei' staat in de dialoog (rij, al geselecteerd) — een tap
    // deactiveert hem.
    final eiRow = find.descendant(
        of: find.byType(AllergenPickerDialog),
        matching: find.widgetWithText(ListTile, 'Ei'));
    expect(eiRow, findsOneWidget);
    await tester.tap(eiRow);
    await tester.pump();

    // 'Klaar' nu actief (selectie != profiel).
    final klaar = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Klaar'));
    expect(klaar.onPressed, isNotNull);

    await tester.tap(find.widgetWithText(FilledButton, 'Klaar'));
    await tester.pumpAndSettle();

    // 'Gluten'-chip blijft; 'Ei' is uit het profiel gehaald.
    expect(find.text('Gluten'), findsOneWidget);
    expect(find.text('Ei'), findsNothing);

    // Bewaren stuurt alleen de resterende lijst (id-lijst).
    await tester.tap(find.widgetWithText(FilledButton, 'Bewaren'));
    await tester.pumpAndSettle();

    final body = _lastPatchMeBody(calls);
    expect(body, isNotNull);
    expect(body!['allergens'], hasLength(1));
    expect(body['allergens'], ['gluten']);
  });

  testWidgets(
      'Kiesdialoog: Klaar is disabled zonder wijziging; Annuleren wijzigt niets',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, calls);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Allergenen beheren'));
    await tester.pumpAndSettle();

    // Nog niets aangeklikt → 'Klaar' disabled.
    var klaar = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Klaar'));
    expect(klaar.onPressed, isNull);

    // Toe- en weer-afvinken = terug bij het originele profiel → nog steeds disabled.
    // (Gescopet op de dialoog: de chip op het scherm erachter toont
    // dezelfde naam.)
    final dialog = find.byType(AllergenPickerDialog);
    final eiRow =
        find.descendant(of: dialog, matching: find.text('Ei'));
    await tester.tap(eiRow);
    await tester.pump();
    await tester.tap(eiRow);
    await tester.pump();
    klaar = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Klaar'));
    expect(klaar.onPressed, isNull);

    // Annuleren → profiel ongewijzigd (beide chips er nog).
    await tester.tap(find.widgetWithText(TextButton, 'Annuleren'));
    await tester.pumpAndSettle();
    expect(find.text('Gluten'), findsOneWidget);
    expect(find.text('Ei'), findsOneWidget);
    expect(_lastPatchMeBody(calls), isNull);
  });

  testWidgets('Wissen leegt de geboortedatum; save stuurt birthDate: ""',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, calls);

    expect(find.text('15/03/1987'), findsOneWidget);
    // "Wissen" = de close-suffixIcon in het Geboortedatum-veld
    // (AppDateField — geen aparte knop meer op smal scherm).
    final dateField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Geboortedatum');
    await tester.tap(
        find.descendant(of: dateField, matching: find.byIcon(Icons.close)));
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
    await _openProfile(tester, calls);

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

  // ── Avatar (API.md §7) ──────────────────────────────────────────────
  //
  // Anders dan de tests hierboven (volledige app-flow via MyApp) wordt
  // de profielpagina **direct** gepompt met een valse avatar-picker:
  // de product-flow gebruikt [ImagePicker] (platform-plugin, niet
  // beschikbaar in unit-tests); de injecteerbare [pickAvatar] houdt de
  // flow (validatie → upload → patchMe → sessie) toch volledig testbaar.

  testWidgets('Tik op avatar → kiesdialoog (géén "wissen" zonder avatar)',
      (tester) async {
    final calls = <http.Request>[];
    await openProfileDirect(tester, _avatarClient(calls));

    await tester.tap(find.byType(AppAvatar));
    await tester.pumpAndSettle();

    expect(find.text('Avatar wijzigen'), findsOneWidget);
    expect(find.text('Kies uit galerij'), findsOneWidget);
    expect(find.text('Maak een foto'), findsOneWidget);
    expect(find.text('Avatar wissen'), findsNothing);
    // Enige call = de allergen-masterlist bij het openen van de pagina;
    // géén `avoidProducts` → géén catalogus-ophaling (bulk-lookup
    /// skippt een lege lijst); de dialoog zelf doet niets.
    expect(
        calls.where((r) => r.url.path == '/recipes/allergens'), hasLength(1));
    expect(calls.where((r) => r.url.path == '/recipes/products'), isEmpty);
    expect(
        calls.where((r) =>
            r.url.path != '/recipes/allergens' &&
            r.url.path != '/recipes/products'),
        isEmpty);
  });

  testWidgets('Met bestaande avatar toont de dialoog "Avatar wissen"',
      (tester) async {
    final calls = <http.Request>[];
    await openProfileDirect(
      tester,
      _avatarClient(calls),
      user: User.fromJson(
          {..._userJson(), 'avatarRef': 'files/h1/avatars/oud.jpg'}),
    );

    await tester.tap(find.byType(AppAvatar));
    await tester.pumpAndSettle();

    expect(find.text('Avatar wissen'), findsOneWidget);
  });

  testWidgets('Galerij: upload (scope=avatars) + PATCH avatarRef + sessie',
      (tester) async {
    final calls = <http.Request>[];
    await openProfileDirect(
        tester, _avatarClient(calls), pickAvatar: _pickAvatarPng);

    await tester.tap(find.byType(AppAvatar));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Kies uit galerij'));
    await tester.pumpAndSettle();

    // Upload: één `POST /files`.
    final uploads =
        calls.where((r) => r.method == 'POST' && r.url.path == '/files');
    expect(uploads, hasLength(1));
    // En de ref koopt via `PATCH /auth/me` (avatarRef).
    final body = _lastPatchMeBody(calls);
    expect(body, isNotNull);
    expect(body!['avatarRef'], 'files/h1/avatars/uuid-1.jpg');
    // De sessie is bijgewerkt (patchMe → session.apply): de user draait
    // nu op de nieuwe ref.
    expect(find.text('Avatar bijgewerkt.'), findsOneWidget);
  });

  testWidgets('Camera: dezelfde flow als galerij', (tester) async {
    final calls = <http.Request>[];
    await openProfileDirect(
        tester, _avatarClient(calls), pickAvatar: _pickAvatarPng);

    await tester.tap(find.byType(AppAvatar));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Maak een foto'));
    await tester.pumpAndSettle();

    final uploads =
        calls.where((r) => r.method == 'POST' && r.url.path == '/files');
    expect(uploads, hasLength(1));
    expect(_lastPatchMeBody(calls)!['avatarRef'], 'files/h1/avatars/uuid-1.jpg');
  });

  testWidgets('Geannuleerde keuze → géén calls', (tester) async {
    final calls = <http.Request>[];
    await openProfileDirect(tester, _avatarClient(calls));
    // pickAvatar = _pickAvatarCancelled (default) → `null`.

    await tester.tap(find.byType(AppAvatar));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Kies uit galerij'));
    await tester.pumpAndSettle();

    // Enige call = de allergen-masterlist bij het openen van de pagina
    /// (géén `avoidProducts` → géén catalogus-ophaling); de geannuleerde
    // keuzeflow zelf doet géén calls.
    expect(
        calls.where((r) => r.url.path == '/recipes/allergens'), hasLength(1));
    expect(calls.where((r) => r.url.path == '/recipes/products'), isEmpty);
    expect(
        calls.where((r) =>
            r.url.path != '/recipes/allergens' &&
            r.url.path != '/recipes/products'),
        isEmpty);
    // De dialoog is dichtgegaan.
    expect(find.text('Kies uit galerij'), findsNothing);
  });

  testWidgets('Avatar > 8 MB → lokale fout, géén upload', (tester) async {
    final calls = <http.Request>[];
    await openProfileDirect(
      tester,
      _avatarClient(calls),
      // 8 MB + 1 — de grootte-check gaat vóór de type-check, dus de
      // inhoud (hier 0xFF) speelt geen rol.
      pickAvatar: (_) async =>
          List<int>.filled(FileService.maxFileBytes + 1, 0xFF),
    );

    await tester.tap(find.byType(AppAvatar));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Kies uit galerij'));
    await tester.pumpAndSettle();

    expect(
      find.text('De afbeelding is groter dan 8 MB. Kies een kleiner bestand.'),
      findsOneWidget,
    );
    expect(calls.where((r) => r.url.path == '/files'), isEmpty);
    expect(_lastPatchMeBody(calls), isNull);
  });

  testWidgets('Ongeldige afbeeldingstype (GIF) → lokale fout, géén upload',
      (tester) async {
    final calls = <http.Request>[];
    await openProfileDirect(
      tester,
      _avatarClient(calls),
      pickAvatar: (_) async =>
          <int>[0x47, 0x49, 0x46, 0x38, 0x39, 0x61], // 'GIF89a'
    );

    await tester.tap(find.byType(AppAvatar));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Kies uit galerij'));
    await tester.pumpAndSettle();

    expect(
      find.text('Alleen JPG- of PNG-afbeeldingen zijn toegestaan.'),
      findsOneWidget,
    );
    expect(calls.where((r) => r.url.path == '/files'), isEmpty);
  });

  testWidgets(
      'Upload-fout (413 van de server) → server-melding, géén PATCH',
      (tester) async {
    final calls = <http.Request>[];
    // Lokale functie (niet closure-assignatie; linter
    // `prefer_function_declarations_over_variables`).
    Future<http.Response> handler(http.Request request) async {
      calls.add(request);
      if (request.method == 'POST' && request.url.path == '/files') {
        return _json(413, {
          'code': 'FILE_TOO_LARGE',
          'message': 'Te groot voor de server.',
        });
      }
      return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
    }
    await openProfileDirect(
        tester, handler, pickAvatar: _pickAvatarPng);

    await tester.tap(find.byType(AppAvatar));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Kies uit galerij'));
    await tester.pumpAndSettle();

    expect(find.text('Te groot voor de server.'), findsOneWidget);
    expect(_lastPatchMeBody(calls), isNull);
  });

  testWidgets(
      'Wissen: PATCH avatarRef="" + DELETE oud bestand + sessie',
      (tester) async {
    final calls = <http.Request>[];
    await openProfileDirect(
      tester,
      _avatarClient(calls),
      user: User.fromJson(
          {..._userJson(), 'avatarRef': 'files/h1/avatars/oud.jpg'}),
    );

    await tester.tap(find.byType(AppAvatar));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Avatar wissen'));
    await tester.pumpAndSettle();

    // `PATCH /auth/me` met `avatarRef: ""` (wissen, API.md §3).
    final body = _lastPatchMeBody(calls);
    expect(body, isNotNull);
    expect(body!['avatarRef'], '');
    // Het oude bestand wordt (best-effort) opgeruimd.
    expect(
      calls.any((r) =>
          r.method == 'DELETE' &&
          r.url.path == '/files/h1/avatars/oud.jpg'),
      isTrue,
    );
    expect(find.text('Avatar verwijderd.'), findsOneWidget);
  });

  testWidgets('Bestaande avatar: AppAvatar laadt via GET /files (auth)',
      (tester) async {
    final calls = <http.Request>[];
    await openProfileDirect(
      tester,
      _avatarClient(calls),
      user: User.fromJson(
          {..._userJson(), 'avatarRef': 'files/h1/avatars/oud.jpg'}),
    );
    await tester.pump();

    // De afbeelding is geladen (GET met de Authorization-header van de
    // ApiClient — niet `Image.network`).
    expect(
      calls.any((r) =>
          r.method == 'GET' &&
          r.url.path == '/files/h1/avatars/oud.jpg'),
      isTrue,
    );
    final avatar = tester.widget<AppAvatar>(find.byType(AppAvatar));
    expect(
      avatar.avatarLoader,
      isNotNull,
      reason: 'de loader (FileService.avatarBytes) moet zijn doorgegeven',
    );
  });

  // ── Te vermijden producten (API.md §3, v0.1.16) ─────────────────────

  testWidgets(
      'Producten picker: toevoegen via sheet → save stuurt alleen avoidProducts',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, calls);

    // De nieuwe sectie + leeg-état.
    expect(find.text('Te vermijden producten'), findsOneWidget);
    expect(find.text('Geen producten te vermijden.'), findsOneWidget);

    // Picker openen (bottom sheet, server-side lijst).
    await tester.tap(find.widgetWithText(OutlinedButton, 'Producten beheren'));
    await tester.pumpAndSettle();

    final sheet = find.byType(ProductPickerSheet);
    // Eerste pagina (size 25) staat er; eigen huishoud-product niet
    // (de picker gebruikt `scope=global` — het profiel kent geen
    // huishouden).
    expect(
        find.descendant(of: sheet, matching: find.text('Rijst')),
        findsOneWidget);
    expect(
        find.descendant(of: sheet, matching: find.text('Eigen mozzarella')),
        findsNothing);
    // De lijst is inderdaad met `scope=global` opgehaald (niet
    // client-side gefilterd).
    expect(
      calls.any((r) =>
          r.method == 'GET' &&
          r.url.path == '/recipes/products' &&
          r.url.queryParameters['scope'] == 'global'),
      isTrue,
    );

    // 'Rijst' selecteren → 'Klaar'.
    await tester.tap(find.descendant(of: sheet, matching: find.text('Rijst')));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Klaar'));
    await tester.pumpAndSettle();

    // Chip met de catalogus-naam (id → naam) op het profielscherm.
    expect(find.widgetWithText(Chip, 'Rijst'), findsOneWidget);

    // Bewaren: alleen het gewijzigde veld in de PATCH-body.
    await tester.tap(find.widgetWithText(FilledButton, 'Bewaren'));
    await tester.pumpAndSettle();
    final body = _lastPatchMeBody(calls);
    expect(body, isNotNull);
    expect(body!.keys, ['avoidProducts']);
    expect(body['avoidProducts'], ['p-rijst']);
  });

  testWidgets(
      'Producten picker: server-side zoek vindt ook producten op latere pagina\'s',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, calls);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Producten beheren'));
    await tester.pumpAndSettle();
    final sheet = find.byType(ProductPickerSheet);

    // 'Vulproduct 40' staat op **pagina 1** (index 40 bij size 25) —
    // niet in de eerste pagina — maar de server-side zoek vindt hem.
    // Alleen echte `Text`-widgets matchen: de zoekbox bevat na invoer
    // dezelfde tekst (EditableText).
    final row = find.descendant(
        of: sheet,
        matching: find.byWidgetPredicate(
            (w) => w is Text && w.data == 'Vulproduct 40'));
    expect(row, findsNothing);

    final search = find.descendant(
        of: sheet, matching: find.byType(TextField));
    await tester.enterText(search, 'Vulproduct 40');
    // Debounce (350 ms) laten afglopen, daarna de request afhandelen.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    // Exact één resultaat; de oorspronkelijke eerste-pagina-items weg.
    expect(row, findsOneWidget);
    expect(
        find.descendant(of: sheet, matching: find.text('Rijst')),
        findsNothing);
    // De zoekterm is als query-param meegestuurd (server-side, niet een
    // client-filter over de geladen pagina's).
    expect(
      calls.any((r) =>
          r.method == 'GET' &&
          r.url.path == '/recipes/products' &&
          r.url.queryParameters['search'] == 'Vulproduct 40'),
      isTrue,
    );
  });

  testWidgets(
      'Producten picker: scrollen laadt de volgende pagina (paginatie)',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, calls);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Producten beheren'));
    await tester.pumpAndSettle();
    final sheet = find.byType(ProductPickerSheet);

    // Eerste pagina is geladen (size 25): 'Vulproduct 1' (index 3) erin,
    // 'Vulproduct 40' (index 40) nog niet.
    expect(
        find.descendant(of: sheet, matching: find.text('Vulproduct 1')),
        findsOneWidget);
    expect(
        find.descendant(of: sheet, matching: find.text('Vulproduct 40')),
        findsNothing);

    // Scrollen tot het item van pagina 1 zichtbaar is — de sheet moet
    // onderaan doorladen (page=1) in plaats van een dead-end te tonen.
    // Expliciete scrollable: er staan twee Scrollables in de sheet
    // (categorierij + productlijst) — de productlijst is de laatste.
    await tester.scrollUntilVisible(
      find.descendant(
        of: sheet,
        matching: find.byWidgetPredicate(
            (w) => w is Text && w.data == 'Vulproduct 40'),
      ),
      120,
      scrollable: find.descendant(
          of: sheet, matching: find.byType(Scrollable).last),
      maxScrolls: 30,
    );
    await tester.pumpAndSettle();

    expect(
        find.descendant(
          of: sheet,
          matching: find.byWidgetPredicate(
              (w) => w is Text && w.data == 'Vulproduct 40'),
        ),
        findsOneWidget);
    // Er zijn nu twee paginavernummers aangevraagd: 0 en 1.
    final pages = calls
        .where((r) =>
            r.method == 'GET' && r.url.path == '/recipes/products')
        .map((r) => r.url.queryParameters['page'])
        .toSet();
    expect(pages, containsAll(<String>['0', '1']));
  });

  testWidgets(
      'Te vermijden producten: chip verwijderen → save stuurt lege lijst (wissen)',
      (tester) async {
    final calls = <http.Request>[];
    // Profiel met één bestaand te-avoid-product.
    await _openProfile(
      tester,
      calls,
      userJson: {..._userJson(), 'avoidProducts': ['p-kaas']},
    );

    // Chip met de catalogus-naam (id `p-kaas` → 'Kaas').
    final chip = find.widgetWithText(Chip, 'Kaas');
    expect(chip, findsOneWidget);

    // Verwijderen (afvink-icoon) → leeg-état.
    // (default-chip-verwijdericoon = `Icons.cancel`, niet `Icons.close`)
    await tester.tap(
        find.descendant(of: chip, matching: find.byIcon(Icons.cancel)));
    await tester.pump();
    expect(find.text('Geen producten te vermijden.'), findsOneWidget);

    // Bewaren: `avoidProducts: []` = wissen (API.md §3, v0.1.16).
    await tester.tap(find.widgetWithText(FilledButton, 'Bewaren'));
    await tester.pumpAndSettle();
    final body = _lastPatchMeBody(calls);
    expect(body, isNotNull);
    expect(body!.keys, ['avoidProducts']);
    expect(body['avoidProducts'], isEmpty);
  });

  // ── Account verwijderen (API.md §3, v0.1.20) ────────────────────────
  // Volledige app-flow via [MyApp]: na succes is de sessie gewist en
  // herbouwt de root terug naar het loginscherm — dus de test dekt óók
  // de uitlog-navigatie (zelfde mechanisme als uitloggen).

  testWidgets(
      'Account verwijderen: bevestigen → 204 → uitgelogd, terug op het loginscherm',
      (tester) async {
    final calls = <http.Request>[];
    await _openProfile(tester, calls);

    // Sectie + knop (actief).
    expect(find.text('Account'), findsOneWidget);
    final deleteButton = find.widgetWithText(OutlinedButton, 'Account verwijderen');
    expect(deleteButton, findsOneWidget);
    expect(tester.widget<OutlinedButton>(deleteButton).onPressed, isNotNull);

    await tester.tap(deleteButton);
    await tester.pumpAndSettle();

    // Bevestigingsdialoog: context + annuleren + bevestigen.
    expect(find.text('Account verwijderen?'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Annuleren'), findsOneWidget);
    final confirm = find.widgetWithText(FilledButton, 'Account verwijderen');
    expect(confirm, findsOneWidget);

    await tester.tap(confirm);
    await tester.pumpAndSettle();

    // `DELETE /auth/account` is gestuurd — geauthenticeerd (de
    // gateway-plaatsing is de auth-header van de ApiClient).
    final deleteCalls = calls
        .where((r) => r.method == 'DELETE' && r.url.path == '/auth/account')
        .toList();
    expect(deleteCalls, hasLength(1));
    expect(deleteCalls.single.headers['Authorization'], isNotNull);

    // Sessie is gewist → terug op het loginscherm (route-stack is
    // teruggepopt naar de root) en het profielscherm is weg.
    expect(find.widgetWithText(FilledButton, 'Inloggen'), findsOneWidget);
    expect(find.text('Profiel'), findsNothing);
    // App-brede bevestiging (blijft zichtbaar na de navigatie).
    expect(find.text('Account verwijderd.'), findsOneWidget);
  });

  testWidgets(
      'Account verwijderen: eigenaar met andere leden → 409, servermelding, nog ingelogd',
      (tester) async {
    final calls = <http.Request>[];
    // Valse gateway die de verwijdering blokkeert (zelfde 409-contract
    // als de server: code CONFLICT + details.households).
    Future<http.Response> blocked(http.Request request) async {
      if (request.method == 'DELETE' && request.url.path == '/auth/account') {
        calls.add(request);
        return _json(409, {
          'code': 'CONFLICT',
          'message':
              'Je bent nog eigenaar van "Testhuis". '
              'Draai eerst het eigenaarschap over, voordat je account '
              'kan worden verwijderd.',
          'details': {'households': ['Testhuis']},
        });
      }
      return _mockGateway(calls)(request);
    }
    await _openProfile(tester, calls, gatewayHandler: blocked);

    await tester.tap(
        find.widgetWithText(OutlinedButton, 'Account verwijderen'));
    await tester.pumpAndSettle();
    await tester.tap(
        find.widgetWithText(FilledButton, 'Account verwijderen'));
    await tester.pumpAndSettle();

    // De Nederlandse 409-melding van de server (benoemt het huishouden).
    expect(
      find.text('Je bent nog eigenaar van "Testhuis". '
          'Draai eerst het eigenaarschap over, voordat je account '
          'kan worden verwijderd.'),
      findsOneWidget,
    );

    // Er is níets gewist: nog steeds op het profielscherm (sessie
    // intact) en de knop is weer actief (niet meer "Wordt verwijderd…").
    expect(find.text('Profiel'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Inloggen'), findsNothing);
    final deleteButton =
        find.widgetWithText(OutlinedButton, 'Account verwijderen');
    expect(tester.widget<OutlinedButton>(deleteButton).onPressed, isNotNull);
    // De call wél verstuurd (de server heeft hem met 409 afgewezen).
    expect(
        calls.where((r) =>
            r.method == 'DELETE' && r.url.path == '/auth/account'),
        hasLength(1));
  });
}
