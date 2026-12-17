import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/api_config.dart';
import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/data/token_backend.dart';
import 'package:frontend/core/data/token_store.dart';
import 'package:frontend/core/widgets/app_date_field.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/inventory/models/inventory_item.dart';
import 'package:frontend/features/inventory/pages/inventory_page.dart';
import 'package:frontend/features/inventory/services/inventory_service.dart';
import 'package:frontend/features/inventory/widgets/add_item_sheet.dart';
import 'package:frontend/features/inventory/widgets/consume_sheet.dart';
import 'package:frontend/features/inventory/widgets/item_action_sheet.dart';
import 'package:frontend/features/inventory/widgets/location_picker_sheet.dart';
import 'package:frontend/features/inventory/widgets/split_sheet.dart';

/// Tests voor de Inventaris-feature (API.md §6 stock-service, v0.1.29):
///
/// - **Model**: `InventoryItem.fromJson` (contract + leniënte defaults),
///   de client-side helpers (`formatOpenedAgo`, `daysUntilExpiry`,
///   `expiryLabel`, `hoursInStaging`, `localDate`, `formatDisplay`).
/// - **Service**: URL/query-parameters en body's per call
///   (`list`, `expiring`, `create`, `patch`, `consume`, `split`, `delete`),
///   het `changed`-signaal en de `isRefreezeRequired`-helper.
/// - **Widget** (Inventaris-tab): leeg-state + chips + FAB, gegroepeerde
///   lijst met badges, filter-chips → server-side parameters, deep-link,
///   "alles gebruiken", de **refreeze-guard** (409 → dialoog → annuleren /
///   bevestigen + retry met `confirmRefreeze: true`), de `thawed`-override
///   en de toevoegen-flow (eigen item + restjes-default + 2-uur-hint).
///
/// De tenant-context komt uit de gateway-headers (AGENTS.md) — de tests
/// bewaken dat géén `householdId` in een body terechtkomt.

http.Response _json(int status, Object body) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

/// ISO `yyyy-MM-dd` (LocalDate-waarde in het contract).
String _date(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Eén `ItemDto` (API.md §6 v0.1.32: `quantity` + statische `unit`;
/// met de v0.1.29-velden `thawed`/`openedAt`/`placedAt`).
Map<String, dynamic> _item({
  String id = 'i1',
  String? locationId = 'loc-k',
  String? customName = 'Varkensvlees',
  String unit = 'kg',
  double quantity = 1,
  DateTime? expiresAt,
  bool thawed = false,
  DateTime? openedAt,
  DateTime? placedAt,
  Map<String, dynamic>? source,
}) =>
    {
      'id': id,
      'locationId': locationId,
      'productId': null,
      'customName': customName,
      'unit': unit,
      'quantity': quantity,
      'expiresAt': expiresAt == null ? null : _date(expiresAt),
      'source': source,
      'createdAt': (placedAt ?? DateTime(2026, 12, 16, 8)).toIso8601String(),
      'thawed': thawed,
      'openedAt': openedAt == null ? null : _date(openedAt),
      'placedAt': (placedAt ?? DateTime(2026, 12, 16, 8)).toIso8601String(),
    };

Map<String, dynamic> _location(
  String id,
  String type,
  String name, {
  String physicalLocation = 'keuken',
}) =>
    {
      'id': id,
      'householdId': 'h1',
      'type': type,
      'name': name,
      'physicalLocation': physicalLocation,
    };

/// Decodeert de request-body (of `null` bij een lege body).
Map<String, dynamic>? _bodyOf(http.BaseRequest request) {
  final r = request as http.Request;
  if (r.bodyBytes.isEmpty) return null;
  return Map<String, dynamic>.from(jsonDecode(utf8.decode(r.bodyBytes)));
}

/// [TextField] met deze `labelText` (deze Flutter-versie heeft géén
/// `find.byLabel`).
Finder _field(String label) => find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == label,
    );

Widget _app(Widget page) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo)),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: [Locale('nl')],
      home: Scaffold(body: page),
    );

/// Sessie met één actief huishouden + een mock-gateway [client].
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

void main() {
  // ── Model ─────────────────────────────────────────────────────────────
  group('InventoryItem (model, API.md §6 v0.1.29)', () {
    test('fromJson leest het volledige contract', () {
      final item = InventoryItem.fromJson(_item(
        id: 'i-x',
        customName: 'Restjes kip',
        expiresAt: DateTime(2026, 12, 19),
        thawed: true,
        openedAt: DateTime(2026, 12, 14),
        placedAt: DateTime(2026, 12, 14, 12, 30),
        source: {'type': 'PREPARED_MEAL', 'recipeId': 'r1'},
      ));
      expect(item.id, 'i-x');
      expect(item.locationId, 'loc-k');
      expect(item.customName, 'Restjes kip');
      expect(item.quantity, 1);
      expect(item.unit, 'kg');
      expect(item.expiresAt, DateTime(2026, 12, 19));
      expect(item.thawed, isTrue);
      expect(item.openedAt, DateTime(2026, 12, 14));
      expect(item.placedAt, DateTime(2026, 12, 14, 12, 30));
      expect(item.source, isNotNull);
      expect(item.source!.isPreparedMeal, isTrue);
      expect(item.source!.recipeId, 'r1');
      expect(item.isStaged, isFalse);
      expect(item.displayName, 'Restjes kip');
    });

    test('fromJson is lenient: ontbrekende velden → defaults', () {
      final before = DateTime.now();
      final item = InventoryItem.fromJson({
        'id': 'i2',
        'locationId': null,
        'quantity': 3,
        'unit': 'stuks',
      });
      expect(item.locationId, isNull);
      expect(item.isStaged, isTrue);
      expect(item.thawed, isFalse, reason: 'default false (nog niet ontdooide)');
      expect(item.openedAt, isNull);
      expect(item.expiresAt, isNull);
      expect(item.source, isNull);
      // `placedAt`/`createdAt` afwezig → nu (defensive fallback).
      expect(item.placedAt.isBefore(before), isFalse);
      expect(item.displayName, 'Product', reason: 'fallback zonder naam');
    });

    test('localDate + formatDisplay', () {
      expect(InventoryItem.localDate(null), isNull);
      expect(InventoryItem.localDate(DateTime(2026, 1, 5)), '2026-01-05');
      expect(InventoryItem.formatDisplay(DateTime(2026, 1, 5)), '05/01/2026');
    });

    test('formatOpenedAgo: vandaag / gisteren / X dagen', () {
      final now = DateTime(2026, 12, 16, 15);
      expect(formatOpenedAgo(DateTime(2026, 12, 16), now), 'vandaag');
      expect(formatOpenedAgo(DateTime(2026, 12, 15), now), 'gisteren');
      expect(formatOpenedAgo(DateTime(2026, 12, 13), now), '3 dagen');
    });

    test('daysUntilExpiry + expiryLabel: alle relaties', () {
      final now = DateTime(2026, 12, 16);
      InventoryItem at(DateTime? expires) => InventoryItem(
            id: 'x',
            quantity: 1,
            unit: 'stuks',
            createdAt: now,
            placedAt: now,
            expiresAt: expires,
          );

      final geen = at(null);
      expect(daysUntilExpiry(geen, now), isNull);
      expect(expiryLabel(geen, now), 'geen verval');

      final verlopen = at(DateTime(2026, 12, 10));
      expect(daysUntilExpiry(verlopen, now), -6);
      expect(expiryLabel(verlopen, now), 'verlopen op 10/12/2026');

      expect(daysUntilExpiry(at(DateTime(2026, 12, 16)), now), 0);
      expect(expiryLabel(at(DateTime(2026, 12, 16)), now), 'vervalt vandaag');

      expect(daysUntilExpiry(at(DateTime(2026, 12, 17)), now), 1);
      expect(expiryLabel(at(DateTime(2026, 12, 17)), now), 'vervalt morgen');

      expect(daysUntilExpiry(at(DateTime(2026, 12, 19)), now), 3);
      expect(expiryLabel(at(DateTime(2026, 12, 19)), now), 'vervalt over 3 d');

      final ver = at(DateTime(2027, 1, 15));
      expect(daysUntilExpiry(ver, now), 30);
      expect(expiryLabel(ver, now), 'tot 15/01/2027');
    });

    test('hoursInStaging telt uren sinds placedAt', () {
      final placed = DateTime(2026, 12, 16, 9);
      final item = InventoryItem(
        id: 'x',
        quantity: 1,
        unit: 'stuks',
        createdAt: placed,
        placedAt: placed,
        locationId: null,
      );
      expect(hoursInStaging(item, DateTime(2026, 12, 16, 12)), 3);
      expect(hoursInStaging(item, DateTime(2026, 12, 16, 9, 30)), 0);
    });
  });

  // ── Service ───────────────────────────────────────────────────────────
  group('InventoryService (API-calls, API.md §6)', () {
    late http.Request? last;
    late MockClient client;

    setUp(() {
      ApiConfig.resetForTests();
      InventoryService.changed.value = 0;
      last = null;
      client = MockClient((request) async {
        last = request;
        return _json(200, <dynamic>[]);
      });
    });

    InventoryService svc() =>
        InventoryService(ApiClient(client: client, store: TokenStore(InMemoryTokenBackend())));

    test('list() zonder filters → plain /stock/inventory', () async {
      await svc().list();
      expect(last!.method, 'GET');
      expect(last!.url.path, '/stock/inventory');
      expect(last!.url.query, '');
    });

    test('list() met filters → query-parameters als strings', () async {
      await svc().list(staged: true, expiringWithin: 7, search: ' melk ');
      expect(last!.url.queryParameters['staged'], 'true');
      expect(last!.url.queryParameters['expiringWithin'], '7');
      expect(last!.url.queryParameters['search'], 'melk',
          reason: 'zoekterm is getrimd');
      expect(last!.url.queryParameters.containsKey('locationId'), isFalse);
    });

    test('list() met alleen search → géén overige parameters', () async {
      await svc().list(search: 'kaas');
      final q = last!.url.queryParameters;
      expect(q, {'search': 'kaas'});
    });

    test('list() parseert Inname- en locatie-items', () async {
      client = MockClient((request) async {
        return _json(200, [
          _item(id: 'a', locationId: null, customName: 'Schaal'),
          _item(id: 'b', customName: 'Varkensvlees'),
        ]);
      });
      final items = await svc().list();
      expect(items, hasLength(2));
      expect(items[0].isStaged, isTrue);
      expect(items[1].isStaged, isFalse);
    });

    test('expiring() → /stock/inventory/expiring?days=…', () async {
      await svc().expiring(days: 3);
      expect(last!.url.path, '/stock/inventory/expiring');
      expect(last!.url.queryParameters['days'], '3');

      await svc().expiring();
      expect(last!.url.queryParameters['days'], '7',
          reason: 'default = config stock.expiry-warning-days (dev 7)');
    });

    test('create() stuurt het contract-body; geen householdId', () async {
      Map<String, dynamic>? body;
      client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/stock/inventory');
        body = _bodyOf(request);
        return _json(201, _item(id: 'nieuw', locationId: null));
      });
      final before = InventoryService.changed.value;
      final item = await svc().create(
        locationId: 'loc-k',
        productId: 'p1',
        quantity: 1,
        unit: 'kg',
        expiresAt: DateTime(2026, 12, 20),
        sourceType: 'PREPARED_MEAL',
        recipeId: 'r1',
        thawed: true,
        openedAt: DateTime(2026, 12, 15),
      );
      expect(body!['locationId'], 'loc-k');
      expect(body!['productId'], 'p1');
      expect(body!['quantity'], 1);
      expect(body!['unit'], 'kg');
      expect(body!['expiresAt'], '2026-12-20');
      expect(body!['source'], {'type': 'PREPARED_MEAL', 'recipeId': 'r1'});
      expect(body!['thawed'], isTrue);
      expect(body!['openedAt'], '2026-12-15');
      expect(body!.containsKey('householdId'), isFalse,
          reason: 'tenant-context komt uit de gateway-headers (AGENTS.md)');
      expect(body!.containsKey('customName'), isFalse);
      expect(item.id, 'nieuw');
      expect(InventoryService.changed.value, before + 1);
    });

    test('create() minimaal → alleen quantity + unit in de body', () async {
      Map<String, dynamic>? body;
      client = MockClient((request) async {
        body = _bodyOf(request);
        return _json(201, _item(id: 'min'));
      });
      await svc().create(quantity: 2, unit: 'stuks');
      expect(body, {'quantity': 2, 'unit': 'stuks'},
          reason: 'null-aware elements laten ongevulde velden weg');
    });

    test('create() restje zonder datum → source mee, géén expiresAt', () async {
      Map<String, dynamic>? body;
      client = MockClient((request) async {
        body = _bodyOf(request);
        return _json(201, _item(id: 'rest', locationId: null));
      });
      await svc().create(
        customName: 'Kip (restje)',
        quantity: 1,
        unit: 'porties',
        sourceType: 'PREPARED_MEAL',
        recipeId: 'r1',
      );
      expect(body!['source'], {'type': 'PREPARED_MEAL', 'recipeId': 'r1'});
      expect(body!.containsKey('expiresAt'), isFalse,
          reason: 'de server vult het restjes-default in (API.md §6)');
    });

    test('patch() stuurt alleen de meegegeven velden', () async {
      Map<String, dynamic>? body;
      client = MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, '/stock/inventory/i1');
        body = _bodyOf(request);
        return _json(200, _item(id: 'i1'));
      });
      await svc().patch('i1', locationId: 'loc-v', thawed: false);
      expect(body, {'locationId': 'loc-v', 'thawed': false});
    });

    test('patch() met staged/confirmRefreeze', () async {
      Map<String, dynamic>? body;
      client = MockClient((request) async {
        body = _bodyOf(request);
        return _json(200, _item(id: 'i1'));
      });
      await svc().patch('i1', staged: true);
      expect(body, {'staged': true});

      await svc().patch('i1', locationId: 'loc-v', confirmRefreeze: true);
      expect(body, {'locationId': 'loc-v', 'confirmRefreeze': true});
    });

    test('patch() bumps het changed-signaal', () async {
      client = MockClient((request) async => _json(200, _item(id: 'i1')));
      final before = InventoryService.changed.value;
      await svc().patch('i1', quantity: 0.5);
      expect(InventoryService.changed.value, before + 1);
    });

    test('consume() volledig → géén body, 204 → null', () async {
      Map<String, dynamic>? body;
      client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/stock/inventory/i1/consume');
        body = _bodyOf(request);
        return http.Response('', 204);
      });
      final before = InventoryService.changed.value;
      final result = await svc().consume('i1');
      expect(body, isNull, reason: 'volledig verbruiken stuurt géén body');
      expect(result, isNull, reason: '204 = het item is verdwenen');
      expect(InventoryService.changed.value, before + 1);
    });

    test('consume() deels → usedQuantity (server trekt af), 200 → item',
        () async {
      Map<String, dynamic>? body;
      client = MockClient((request) async {
        body = _bodyOf(request);
        return _json(200, _item(id: 'i1', quantity: 0.75, unit: 'kg'));
      });
      final remaining = await svc()
          .consume('i1', usedQuantity: 0.25, usedUnit: 'kg');
      expect(body, {'usedQuantity': 0.25, 'usedUnit': 'kg'});
      expect(remaining, isNotNull);
      expect(remaining!.quantity, 0.75);
    });

    test('split() stuurt alleen het nieuwe stuk + doellocatie', () async {
      Map<String, dynamic>? body;
      client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/stock/inventory/i1/split');
        body = _bodyOf(request);
        return _json(201, _item(id: 'nieuw', quantity: 0.25, unit: 'kg'));
      });
      final before = InventoryService.changed.value;
      final item = await svc().split(
        'i1',
        splitQuantity: 0.25,
        splitUnit: 'kg',
        locationId: 'loc-v',
      );
      expect(body, {
        'splitQuantity': 0.25,
        'splitUnit': 'kg',
        'locationId': 'loc-v',
      });
      expect(item.id, 'nieuw');
      expect(InventoryService.changed.value, before + 1);
    });

    test('split() met bevestiging → confirmRefreeze in de body', () async {
      Map<String, dynamic>? body;
      client = MockClient((request) async {
        body = _bodyOf(request);
        return _json(201, _item(id: 'nieuw'));
      });
      await svc().split(
        'i1',
        splitQuantity: 0.25,
        locationId: 'loc-v',
        confirmRefreeze: true,
      );
      expect(body!['confirmRefreeze'], isTrue);
    });

    test('delete() → DELETE /stock/inventory/{id}', () async {
      client = MockClient((request) async {
        expect(request.method, 'DELETE');
        last = request;
        return http.Response('', 204);
      });
      final before = InventoryService.changed.value;
      await svc().delete('i1');
      expect(last!.url.path, '/stock/inventory/i1');
      expect(InventoryService.changed.value, before + 1);
    });

    test('isRefreezeRequired herkent alleen de juiste code', () {
      final refreeze = ApiException(
        status: 409,
        code: 'REFREEZE_CONFIRMATION_REQUIRED',
        message: 'x',
      );
      final andere = ApiException(status: 409, code: 'CONFLICT', message: 'x');
      final validatie =
          ApiException(status: 400, code: 'VALIDATION_ERROR', message: 'x');
      expect(InventoryService.isRefreezeRequired(refreeze), isTrue);
      expect(InventoryService.isRefreezeRequired(andere), isFalse);
      expect(InventoryService.isRefreezeRequired(validatie), isFalse);
    });
  });

  // ── Widget ────────────────────────────────────────────────────────────
  group('InventoryPage (Inventaris-tab)', () {
    setUp(() {
      ApiConfig.resetForTests();
      InventoryService.changed.value = 0;
    });

    testWidgets('lege voorraad → empty-state + chips + FAB', (tester) async {
      final auth = _auth(MockClient((request) async {
        if (request.url.path == '/stock/inventory') {
          return _json(200, <dynamic>[]);
        }
        if (request.url.path == '/stock/locations') {
          return _json(200, <dynamic>[]);
        }
        return _json(404, {});
      }));
      await tester.pumpWidget(_app(InventoryPage(auth: auth)));
      await tester.pumpAndSettle();

      expect(find.text('Nog geen voorraad.'), findsOneWidget);
      expect(find.byTooltip('Voorraad toevoegen'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Alle'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Inname'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Verlopend'), findsOneWidget);
      // Locatie-dropdown (standaard "Alle locaties").
      expect(find.text('Alle locaties'), findsOneWidget);
      expect(_field('Zoeken'), findsOneWidget);
    });

    testWidgets('items gegroepeerd: Inname eerst, daarna locaties + badges',
        (tester) async {
      final now = DateTime.now();
      final auth = _auth(MockClient((request) async {
        if (request.url.path == '/stock/inventory') {
          return _json(200, [
            // Inname (±3 uur geleden) + bederfelijke (vandaag vervalt).
            _item(
              id: 'i-s',
              locationId: null,
              customName: 'Aanbieding',
              quantity: 1,
              unit: 'pak',
              // +1 min buffer: `hoursInStaging` rondt af op hele uren.
              placedAt: now.subtract(const Duration(hours: 3, minutes: 1)),
            ),
            _item(
              id: 'i-k',
              locationId: 'loc-k',
              customName: 'Varkensvlees',
              thawed: true,
              openedAt: now.subtract(const Duration(days: 1)),
              expiresAt: now,
            ),
            _item(
              id: 'i-v',
              locationId: 'loc-v',
              customName: 'Erwten',
              expiresAt: now.add(const Duration(days: 30)),
            ),
          ]);
        }
        if (request.url.path == '/stock/locations') {
          return _json(200, [
            _location('loc-k', 'IJSKAST', 'Koelkast'),
            _location('loc-v', 'DIEPVRIEZER', 'Vriezer'),
          ]);
        }
        return _json(404, {});
      }));
      await tester.pumpWidget(_app(InventoryPage(auth: auth)));
      await tester.pumpAndSettle();

      // Alle secties + items, Inname bovenaan. (De locatie-dropdown toont
      // de samengestelde tekst "Koelkast · keuken" — geen clash.)
      expect(find.text('Inname — nog niet weggelaten'), findsOneWidget);
      expect(find.text('Koelkast'), findsOneWidget);
      expect(find.text('Vriezer'), findsOneWidget);
      expect(find.text('Aanbieding'), findsOneWidget);
      expect(find.text('Varkensvlees'), findsOneWidget);
      expect(find.text('Erwten'), findsOneWidget);

      // Inname-subtitle met de uren.
      expect(find.text('1 item · 3 uur geleden'), findsOneWidget);
      // Locatie-subtitles (type · ruimte).
      expect(find.text('IJskast · keuken'), findsOneWidget);
      expect(find.text('Diepvriezer · keuken'), findsOneWidget);

      // Badges op de item-kaart: ontdooide + geopend.
      expect(find.byIcon(Icons.ac_unit), findsOneWidget);
      expect(find.byIcon(Icons.open_with), findsOneWidget);
      // Verval-tekst in de subtitle van de Varkensvlees-kaart.
      expect(find.textContaining('vervalt vandaag'), findsOneWidget);
    });

    testWidgets('filter-chips sturen de server-side parameters', (tester) async {
      final requests = <Uri>[];
      final auth = _auth(MockClient((request) async {
        if (request.url.path == '/stock/inventory') {
          requests.add(request.url);
          if (request.url.queryParameters['staged'] == 'true') {
            return _json(200, [
              _item(id: 'a', locationId: null, customName: 'Schaal'),
            ]);
          }
          return _json(200, [
            _item(id: 'a', locationId: null, customName: 'Schaal'),
            _item(id: 'b', customName: 'Varkensvlees'),
          ]);
        }
        if (request.url.path == '/stock/locations') {
          return _json(200, [_location('loc-k', 'IJSKAST', 'Koelkast')]);
        }
        return _json(404, {});
      }));
      await tester.pumpWidget(_app(InventoryPage(auth: auth)));
      await tester.pumpAndSettle();
      expect(find.text('Varkensvlees'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Inname'));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['staged'], 'true');
      expect(find.text('Varkensvlees'), findsNothing);
      expect(find.text('Schaal'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Verlopend'));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['expiringWithin'], '7');

      await tester.tap(find.widgetWithText(ChoiceChip, 'Alle'));
      await tester.pumpAndSettle();
      expect(requests.last.query, '');
      expect(find.text('Varkensvlees'), findsOneWidget);
    });

    testWidgets('locatie-dropdown: gesorteerd op ruimte, stuurt locationId',
        (tester) async {
      final requests = <Uri>[];
      final all = <Map<String, dynamic>>[
        _item(id: 'i-a', locationId: 'loc-a', customName: 'Kaas'),
        _item(id: 'i-b', locationId: 'loc-b', customName: 'Kip'),
        _item(id: 'i-c', locationId: 'loc-c', customName: 'Rijst'),
      ];
      final auth = _auth(MockClient((request) async {
        if (request.url.path == '/stock/inventory') {
          requests.add(request.url);
          final loc = request.url.queryParameters['locationId'];
          if (loc == null) return _json(200, all);
          return _json(200,
              all.where((i) => i['locationId'] == loc).toList());
        }
        if (request.url.path == '/stock/locations') {
          // Deliberately in een willekeurige "server-volgorde" — de
          // dropdown sorteert zelf op fysieke ruimte, dan op naam.
          return _json(200, [
            _location('loc-a', 'IJSKAST', 'IJskast',
                physicalLocation: 'zolder'),
            _location('loc-b', 'DIEPVRIEZER', 'Vriezer'),
            _location('loc-c', 'ANDER', 'Voorraadkast'),
          ]);
        }
        return _json(404, {});
      }));
      await tester.pumpWidget(_app(InventoryPage(auth: auth)));
      await tester.pumpAndSettle();

      // De dropdown is er (met de "Alle locaties"-standaardwaarde);
      // de locatie-chips zijn er niet meer.
      expect(find.text('Alle locaties'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'IJskast'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Vriezer'), findsNothing);

      // Menu openen → items gesorteerd: keuken < zolder,
      // en binnen keuken op naam (Voorraadkast < Vriezer).
      await tester.tap(
          find.widgetWithText(DropdownButtonFormField<String?>, 'Alle locaties'));
      await tester.pumpAndSettle();
      final labels = tester
          .widgetList<DropdownMenuItem<String?>>(
              find.byType(DropdownMenuItem<String?>))
          .map((m) => (m.child as Text).data)
          .toList();
      // Het eerste item is de gesloten label (ook een
      // DropdownMenuItem); de echte menu-items volgen.
      expect(
        labels.sublist(1),
        ['Alle locaties', 'Voorraadkast · keuken', 'Vriezer · keuken',
         'IJskast · zolder'],
        reason: 'dropdown gesorteerd op fysieke ruimte, dan naam',
      );

      // "IJskast · zolder" kiezen → alleen loc-a-items,
      // met locationId in de request. (Expliciet het menu-item:
      // de sectie-subtitle "type · ruimte" kan dezelfde tekst zijn.)
      await tester
          .tap(find.widgetWithText(DropdownMenuItem<String?>, 'IJskast · zolder'));
      await tester.pumpAndSettle();
      expect(requests.last.queryParameters['locationId'], 'loc-a');
      expect(find.text('Kaas'), findsOneWidget);
      expect(find.text('Kip'), findsNothing);
      expect(find.text('Rijst'), findsNothing);

      // Terug naar "Alle locaties" → géén locationId, alle items weer.
      await tester.tap(
          find.widgetWithText(DropdownButtonFormField<String?>, 'IJskast · zolder'));
      await tester.pumpAndSettle();
      await tester
          .tap(find.widgetWithText(DropdownMenuItem<String?>, 'Alle locaties'));
      await tester.pumpAndSettle();
      expect(requests.last.query, '');
      expect(find.text('Kaas'), findsOneWidget);
      expect(find.text('Kip'), findsOneWidget);
      expect(find.text('Rijst'), findsOneWidget);
    });

    testWidgets('deep-link: filter + filterVersion → chip/dropdown + parameter',
        (tester) async {
      final requests = <Uri>[];
      final auth = _auth(MockClient((request) async {
        if (request.url.path == '/stock/inventory') {
          requests.add(request.url);
          return _json(200, <dynamic>[]);
        }
        if (request.url.path == '/stock/locations') {
          return _json(200, [_location('loc-k', 'IJSKAST', 'Koelkast')]);
        }
        return _json(404, {});
      }));
      await tester.pumpWidget(_app(InventoryPage(
        auth: auth,
        filter: 'verlopend',
        filterVersion: 1,
      )));
      await tester.pumpAndSettle();

      expect(requests.first.queryParameters['expiringWithin'], '7');
      final chip = tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Verlopend'));
      expect(chip.selected, isTrue, reason: 'deep-link-chip is actief');

      // Herhaalde deep-link met een andere waarde (locatie) — de
      // filterVersion-zwartverandering moet die eveneens toepassen.
      await tester.pumpWidget(_app(InventoryPage(
        auth: auth,
        filter: 'loc:loc-k',
        filterVersion: 2,
      )));
      await tester.pumpAndSettle();

      expect(requests.last.queryParameters['locationId'], 'loc-k');
      // De dropdown toont de deep-geïnkeerde locatie.
      expect(find.text('Koelkast · keuken'), findsOneWidget);
      // De "Verlopend"-chip is nu uit.
      final verlopend = tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Verlopend'));
      expect(verlopend.selected, isFalse);
    });

    testWidgets('Gebruiken → alles → bevestiging → 204 → item verdwenen',
        (tester) async {
      var consumed = false;
      final auth = _auth(MockClient((request) async {
        if (request.url.path == '/stock/inventory') {
          return _json(200, consumed
              ? <dynamic>[]
              : [_item(id: 'i1', customName: 'Melk')]);
        }
        if (request.url.path == '/stock/locations') {
          return _json(200, [_location('loc-k', 'IJSKAST', 'Koelkast')]);
        }
        if (request.method == 'POST' &&
            request.url.path == '/stock/inventory/i1/consume') {
          expect(request.bodyBytes, isEmpty);
          consumed = true;
          return http.Response('', 204);
        }
        return _json(404, {});
      }));
      await tester.pumpWidget(_app(InventoryPage(auth: auth)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Melk'));
      await tester.pumpAndSettle();
      expect(find.byType(ItemActionSheet), findsOneWidget);

      await tester.tap(find.text('Alles gebruiken'));
      await tester.pumpAndSettle();
      expect(find.text('Alles gebruiken?'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Gebruiken'));
      await tester.pumpAndSettle();

      expect(find.text('Volledig gebruikt.'), findsOneWidget);
      expect(find.byType(ItemActionSheet), findsNothing);
      // De pagina herlaadt (changed-signaal) → het item is er niet meer.
      expect(find.text('Nog geen voorraad.'), findsOneWidget);
    });

    testWidgets(
        'refreeze-guard: 409 → dialoog → Annuleren → géén retry, sheet open',
        (tester) async {
      final patches = <Map<String, dynamic>?>[];
      final auth = _auth(MockClient((request) async {
        if (request.method == 'PATCH' &&
            request.url.path == '/stock/inventory/i1') {
          final body = _bodyOf(request);
          patches.add(body);
          if (body?['confirmRefreeze'] != true) {
            return _json(409, {
              'code': 'REFREEZE_CONFIRMATION_REQUIRED',
              'message':
                  'Dit item is ontdooide — herinvriezen niet aangeraden.',
            });
          }
          return _json(200, _item(id: 'i1', locationId: 'loc-v'));
        }
        if (request.url.path == '/stock/inventory') {
          return _json(200, [
            _item(id: 'i1', customName: 'Kip', thawed: true),
          ]);
        }
        if (request.url.path == '/stock/locations') {
          return _json(200, [
            _location('loc-k', 'IJSKAST', 'Koelkast'),
            _location('loc-v', 'DIEPVRIEZER', 'Vriezer'),
          ]);
        }
        return _json(404, {});
      }));
      await tester.pumpWidget(_app(InventoryPage(auth: auth)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Kip'));
      await tester.pumpAndSettle();
      expect(find.byType(ItemActionSheet), findsOneWidget);

      // Tab-layout: eerst de "Verplaatsen"-tab kiezen (gescoped op de
      // tab-balk — de quick-action-knop op de kaart heet ook zo).
      // NB: `byType` vergelijkt runtimeType → de generics moeten kloppen.
      await tester.tap(find.descendant(
        of: find.byType(SegmentedButton<int>),
        matching: find.text('Verplaatsen'),
      ));
      await tester.pumpAndSettle();
      // readOnly-AppTextField: de tap op de label-tekst landt op het
      // Editable van het veld zelf (daardoor de warnIfMissed-aanduiding);
      // het velds `onTap` (= _move) wordt wél getriggerd.
      await tester.tap(find.textContaining('Verplaatsen naar'),
          warnIfMissed: false);
      await tester.pumpAndSettle();
      // Locatie-picker: de Vriezer-rij kiezen (gescoped op de picker —
      // de pagina achterin toont ook secties met locatienamen).
      await tester.tap(find.descendant(
        of: find.byType(LocationPickerSheet),
        matching: find.text('Vriezer'),
      ));
      await tester.pumpAndSettle();

      // De 409 is afgevangen → bevestigingsdialoog, géén crash.
      expect(find.text('Ontdooide product invriezen?'), findsOneWidget);

      await tester.tap(find.text('Annuleren'));
      await tester.pumpAndSettle();

      expect(patches, hasLength(1),
          reason: 'geen retry na annuleren');
      expect(patches.single?['confirmRefreeze'], isNot(isTrue));
      expect(find.byType(ItemActionSheet), findsOneWidget,
          reason: 'na annuleren blijft de actie-sheet open');
    });

    testWidgets(
        'refreeze-guard: 409 → dialoog → "Toch invriezen" → retry met '
        'confirmRefreeze=true', (tester) async {
      final patches = <Map<String, dynamic>?>[];
      final auth = _auth(MockClient((request) async {
        if (request.method == 'PATCH' &&
            request.url.path == '/stock/inventory/i1') {
          final body = _bodyOf(request);
          patches.add(body);
          if (body?['confirmRefreeze'] != true) {
            return _json(409, {
              'code': 'REFREEZE_CONFIRMATION_REQUIRED',
              'message':
                  'Dit item is ontdooide — herinvriezen niet aangeraden.',
            });
          }
          return _json(200, _item(id: 'i1', locationId: 'loc-v'));
        }
        if (request.url.path == '/stock/inventory') {
          return _json(200, [
            _item(id: 'i1', customName: 'Kip', thawed: true),
          ]);
        }
        if (request.url.path == '/stock/locations') {
          return _json(200, [
            _location('loc-k', 'IJSKAST', 'Koelkast'),
            _location('loc-v', 'DIEPVRIEZER', 'Vriezer'),
          ]);
        }
        return _json(404, {});
      }));
      await tester.pumpWidget(_app(InventoryPage(auth: auth)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Kip'));
      await tester.pumpAndSettle();
      // Tab-layout: eerst de "Verplaatsen"-tab kiezen (gescoped op de
      // tab-balk — de quick-action-knop op de kaart heet ook zo).
      // NB: `byType` vergelijkt runtimeType → de generics moeten kloppen.
      await tester.tap(find.descendant(
        of: find.byType(SegmentedButton<int>),
        matching: find.text('Verplaatsen'),
      ));
      await tester.pumpAndSettle();
      // readOnly-AppTextField: de tap op de label-tekst landt op het
      // Editable van het veld zelf (daardoor de warnIfMissed-aanduiding);
      // het velds `onTap` (= _move) wordt wél getriggerd.
      await tester.tap(find.textContaining('Verplaatsen naar'),
          warnIfMissed: false);
      await tester.pumpAndSettle();
      // De Vriezer-rij in de picker (gescoped — de pagina achterin toont
      // ook secties met locatienamen).
      await tester.tap(find.descendant(
        of: find.byType(LocationPickerSheet),
        matching: find.text('Vriezer'),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Ontdooide product invriezen?'), findsOneWidget);

      await tester.tap(find.text('Toch invriezen'));
      await tester.pumpAndSettle();

      expect(patches, hasLength(2));
      expect(patches[0]?['confirmRefreeze'], isNot(isTrue),
          reason: 'eerste poging zonder bevestiging');
      expect(patches[1]?['confirmRefreeze'], isTrue,
          reason: 'retry met de expliciete bevestiging');
      expect(find.text('Verplaatst naar Vriezer.'), findsOneWidget);
      expect(find.byType(ItemActionSheet), findsNothing,
          reason: 'de sheet sluit na succes');
    });

    testWidgets('thawed-switch → PATCH thawed=true → badge, sheet blijft open',
        (tester) async {
      Map<String, dynamic>? patchBody;
      final auth = _auth(MockClient((request) async {
        if (request.method == 'PATCH' &&
            request.url.path == '/stock/inventory/i1') {
          patchBody = _bodyOf(request);
          return _json(200,
              _item(id: 'i1', customName: 'Kip', thawed: true));
        }
        if (request.url.path == '/stock/inventory') {
          return _json(200, [_item(id: 'i1', customName: 'Kip')]);
        }
        if (request.url.path == '/stock/locations') {
          return _json(200, [_location('loc-k', 'IJSKAST', 'Koelkast')]);
        }
        return _json(404, {});
      }));
      await tester.pumpWidget(_app(InventoryPage(auth: auth)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Kip'));
      await tester.pumpAndSettle();
      expect(find.byType(ItemActionSheet), findsOneWidget);

      // De ontdooide-switch staat in de "Verplaatsen"-tab (tab-layout):
      // eerst tab kiezen (gescoped op de tab-balk — de quick-action-knop
      // op de kaart heet ook zo). `byType` = runtimeType → generics meenemen.
      await tester.tap(find.descendant(
        of: find.byType(SegmentedButton<int>),
        matching: find.text('Verplaatsen'),
      ));
      await tester.pumpAndSettle();

      // De ontdooide-switch toeren (was uit → nu aan). De nearest
      // scrollable-ancestor van de switch = de sheet-scroll zelf (elk
      // tekstveld heeft óók een eigen `Scrollable`, dus géén
      // `byType(Scrollable)` over de hele sheet).
      final switchFinder = find.byType(SwitchListTile);
      await tester.scrollUntilVisible(
        switchFinder,
        300,
        scrollable: find.ancestor(
          of: switchFinder,
          matching: find.byType(Scrollable),
        ).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      expect(patchBody, isNotNull);
      expect(patchBody?['thawed'], isTrue);
      expect(find.byType(ItemActionSheet), findsOneWidget,
          reason: 'status-wijzigingen houden de sheet open');
      expect(find.text('Ontdooide-status aangezet.'), findsOneWidget);
      // De badge toont de nieuwe server-waarde.
      expect(find.text('Ontdooide'), findsNWidgets(2),
          reason: 'badge + switch-titel');
    });

    testWidgets('toevoegen (eigen item): body + 2-uur-hint + lijst-update',
        (tester) async {
      Map<String, dynamic>? body;
      var created = false;
      final auth = _auth(MockClient((request) async {
        // POST eerst: de GET-branche (zelfde pad) mag de create-call
        // niet afvangen, anders is er geen JSON-Map-lijst te parsen.
        if (request.method == 'POST' &&
            request.url.path == '/stock/inventory') {
          body = _bodyOf(request);
          created = true;
          return _json(201, _item(
            id: 'nieuw',
            locationId: null,
            customName: 'Zelfgemaakte chutney',
            quantity: 2,
            unit: 'fles',
          ));
        }
        if (request.url.path == '/stock/inventory') {
          return _json(200, created
              ? [_item(
                  id: 'nieuw',
                  locationId: null,
                  customName: 'Zelfgemaakte chutney',
                  quantity: 2,
                  unit: 'fles',
                )]
              : <dynamic>[]);
        }
        if (request.url.path == '/stock/locations') {
          return _json(200, [_location('loc-k', 'IJSKAST', 'Koelkast')]);
        }
        return _json(404, {});
      }));
      await tester.pumpWidget(_app(InventoryPage(auth: auth)));
      await tester.pumpAndSettle();

      // FAB → toevoegen-sheet.
      await tester.tap(find.byTooltip('Voorraad toevoegen'));
      await tester.pumpAndSettle();
      expect(find.byType(AddItemSheet), findsOneWidget);
      expect(find.text('Voorraad toevoegen'), findsOneWidget);

      // Modus "Eigen item".
      await tester.tap(find.text('Eigen item'));
      await tester.pumpAndSettle();

      await tester.enterText(_field('Naam'), 'Zelfgemaakte chutney');
      await tester.enterText(_field('Aantal'), '2');
      await tester.enterText(_field('Eenheid'), 'fles');

      // Default-locatie is de Inname → de 2-uur-hint is zichtbaar.
      expect(find.text('Inname (nog niet weggelaten)'), findsOneWidget);
      expect(
          find.textContaining('Zet het binnen 2 uur'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Toevoegen'));
      await tester.pumpAndSettle();

      expect(body, isNotNull);
      expect(body!['customName'], 'Zelfgemaakte chutney');
      expect(body!['unit'], 'fles');
      expect(body!['quantity'], 2);
      expect(body!.containsKey('locationId'), isFalse,
          reason: 'afwezig = Inname (staging)');
      expect(body!.containsKey('householdId'), isFalse);
      expect(body!.containsKey('expiresAt'), isFalse);

      expect(find.text('Toegevoegd aan de voorraad.'), findsOneWidget);
      expect(find.byType(AddItemSheet), findsNothing);
      // changed-signaal → de lijst toont het nieuwe item.
      expect(find.text('Zelfgemaakte chutney'), findsOneWidget);
    });

    testWidgets('toevoegen (restje): +3-dagen-default + receptlink-rij',
        (tester) async {
      final auth = _auth(MockClient((request) async {
        if (request.url.path == '/stock/inventory') {
          return _json(200, <dynamic>[]);
        }
        if (request.url.path == '/stock/locations') {
          return _json(200, <dynamic>[]);
        }
        return _json(404, {});
      }));
      await tester.pumpWidget(_app(InventoryPage(auth: auth)));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Voorraad toevoegen'));
      await tester.pumpAndSettle();

      // Modus "Restje".
      await tester.tap(find.text('Restje'));
      await tester.pumpAndSettle();

      // De vervaldatum is voorgesteld: +3 dagen (koelkast/Inname-default).
      final dateField = tester.widget<AppDateField>(find.byWidgetPredicate(
        (w) => w is AppDateField && w.label == 'Vervaldatum (optioneel)',
      ));
      final d = DateTime.now().add(const Duration(days: 3));
      final expected =
          '${d.day.toString().padLeft(2, '0')}/'
          '${d.month.toString().padLeft(2, '0')}/${d.year}';
      expect(dateField.controller.text, expected,
          reason: 'restjes-default = vandaag + 3 dagen');
      expect(find.textContaining('Standaard voor restjes: +3 dagen'),
          findsOneWidget);

      // De optionele receptlink-rij is er.
      expect(_field('Recept (optioneel)'), findsOneWidget);
      expect(find.text('Geen recept gekoppeld.'), findsOneWidget);
    });

    // ── Quick-actions (v0.1.30) ─────────────────────────────────────────

    testWidgets('quick-acties: Verbruiken/Verplaatsen/Splitsen op de kaart',
        (tester) async {
      final auth = _auth(MockClient((request) async {
        if (request.url.path == '/stock/inventory') {
          return _json(200, [_item(id: 'i1', customName: 'Melk')]);
        }
        if (request.url.path == '/stock/locations') {
          return _json(200, [_location('loc-k', 'IJSKAST', 'Koelkast')]);
        }
        return _json(404, {});
      }));
      await tester.pumpWidget(_app(InventoryPage(auth: auth)));
      await tester.pumpAndSettle();

      // De drie quick-actieknoppen op de item-kaart.
      expect(find.widgetWithText(TextButton, 'Verbruiken'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Verplaatsen'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Splitsen'), findsOneWidget);
    });

    testWidgets('quick Verbruiken → alles → bevestig → 204 → verdwenen',
        (tester) async {
      var consumed = false;
      final auth = _auth(MockClient((request) async {
        if (request.url.path == '/stock/inventory') {
          return _json(200, consumed
              ? <dynamic>[]
              : [_item(id: 'i1', customName: 'Melk')]);
        }
        if (request.url.path == '/stock/locations') {
          return _json(200, [_location('loc-k', 'IJSKAST', 'Koelkast')]);
        }
        if (request.method == 'POST' &&
            request.url.path == '/stock/inventory/i1/consume') {
          expect(request.bodyBytes, isEmpty,
              reason: 'volledig verbruiken stuurt géén body');
          consumed = true;
          return http.Response('', 204);
        }
        return _json(404, {});
      }));
      await tester.pumpWidget(_app(InventoryPage(auth: auth)));
      await tester.pumpAndSettle();

      // Quick-actie "Verbruiken" → de modal.
      await tester.tap(find.text('Verbruiken'));
      await tester.pumpAndSettle();
      expect(find.byType(ConsumeSheet), findsOneWidget);
      // De modal toont "alles" én het invulveld voor wat je gebruikt hebt.
      expect(find.widgetWithText(FilledButton, 'Alles gebruiken'),
          findsOneWidget);
      expect(_field('Wat je gebruikt hebt (van 1 kg)'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Alles gebruiken'));
      await tester.pumpAndSettle();
      expect(find.text('Alles gebruiken?'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Gebruiken'));
      await tester.pumpAndSettle();

      expect(find.text('"Melk" volledig gebruikt.'), findsOneWidget);
      expect(find.byType(ConsumeSheet), findsNothing);
      // changed-signaal → de lijst toont het lege state.
      expect(find.text('Nog geen voorraad.'), findsOneWidget);
    });

    testWidgets(
        'quick Verbruiken → deels: "wat je gebruikt hebt" → body usedQuantity',
        (tester) async {
      Map<String, dynamic>? body;
      final auth = _auth(MockClient((request) async {
        if (request.method == 'POST' &&
            request.url.path == '/stock/inventory/i1/consume') {
          body = _bodyOf(request);
          return _json(200,
              _item(id: 'i1', customName: 'Melk', quantity: 0.75, unit: 'kg'));
        }
        if (request.url.path == '/stock/inventory') {
          return _json(200, [_item(id: 'i1', customName: 'Melk')]);
        }
        if (request.url.path == '/stock/locations') {
          return _json(200, [_location('loc-k', 'IJSKAST', 'Koelkast')]);
        }
        return _json(404, {});
      }));
      await tester.pumpWidget(_app(InventoryPage(auth: auth)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Verbruiken'));
      await tester.pumpAndSettle();

      await tester.enterText(_field('Wat je gebruikt hebt (van 1 kg)'), '0,25');
      await tester.tap(find.widgetWithText(OutlinedButton, 'Deels gebruiken'));
      await tester.pumpAndSettle();

      expect(body, {'usedQuantity': 0.25, 'usedUnit': 'kg'},
          reason: 'het veld = wat je gebruikt hebt — de server trekt af');
      expect(find.text('Deels gebruikt — over: 0,75 kg.'), findsOneWidget);
      expect(find.byType(ConsumeSheet), findsNothing);
    });

    testWidgets('quick Verplaatsen → picker → PATCH locationId',
        (tester) async {
      Map<String, dynamic>? body;
      final auth = _auth(MockClient((request) async {
        if (request.method == 'PATCH' &&
            request.url.path == '/stock/inventory/i1') {
          body = _bodyOf(request);
          return _json(200,
              _item(id: 'i1', customName: 'Kip', locationId: 'loc-v'));
        }
        if (request.url.path == '/stock/inventory') {
          return _json(200, [_item(id: 'i1', customName: 'Kip')]);
        }
        if (request.url.path == '/stock/locations') {
          return _json(200, [
            _location('loc-k', 'IJSKAST', 'Koelkast'),
            _location('loc-v', 'DIEPVRIEZER', 'Vriezer'),
          ]);
        }
        return _json(404, {});
      }));
      await tester.pumpWidget(_app(InventoryPage(auth: auth)));
      await tester.pumpAndSettle();

      // Quick-actie "Verplaatsen" → directe locatie-picker (geen
      // tussen-sheet).
      await tester.tap(find.widgetWithText(TextButton, 'Verplaatsen'));
      await tester.pumpAndSettle();
      expect(find.byType(LocationPickerSheet), findsOneWidget);

      // De Vriezer-rij kiezen (gescoped — de pagina toont ook secties).
      await tester.tap(find.descendant(
        of: find.byType(LocationPickerSheet),
        matching: find.text('Vriezer'),
      ));
      await tester.pumpAndSettle();

      expect(body, {'locationId': 'loc-v'});
      expect(find.text('Verplaatst naar Vriezer.'), findsOneWidget);
    });

    testWidgets(
        'quick Verplaatsen: refreeze-guard 409 → "Toch invriezen" → retry',
        (tester) async {
      final patches = <Map<String, dynamic>?>[];
      final auth = _auth(MockClient((request) async {
        if (request.method == 'PATCH' &&
            request.url.path == '/stock/inventory/i1') {
          final body = _bodyOf(request);
          patches.add(body);
          if (body?['confirmRefreeze'] != true) {
            return _json(409, {
              'code': 'REFREEZE_CONFIRMATION_REQUIRED',
              'message':
                  'Dit item is ontdooide — herinvriezen niet aangeraden.',
            });
          }
          return _json(200, _item(id: 'i1', locationId: 'loc-v'));
        }
        if (request.url.path == '/stock/inventory') {
          return _json(200, [_item(id: 'i1', customName: 'Kip', thawed: true)]);
        }
        if (request.url.path == '/stock/locations') {
          return _json(200, [
            _location('loc-k', 'IJSKAST', 'Koelkast'),
            _location('loc-v', 'DIEPVRIEZER', 'Vriezer'),
          ]);
        }
        return _json(404, {});
      }));
      await tester.pumpWidget(_app(InventoryPage(auth: auth)));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'Verplaatsen'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
        of: find.byType(LocationPickerSheet),
        matching: find.text('Vriezer'),
      ));
      await tester.pumpAndSettle();

      // De 409 is afgevangen → bevestigingsdialoog.
      expect(find.text('Ontdooide product invriezen?'), findsOneWidget);

      await tester.tap(find.text('Toch invriezen'));
      await tester.pumpAndSettle();

      expect(patches, hasLength(2));
      expect(patches[0]?['confirmRefreeze'], isNot(isTrue),
          reason: 'eerste poging zonder bevestiging');
      expect(patches[1]?['confirmRefreeze'], isTrue,
          reason: 'retry met de expliciete bevestiging');
      expect(find.text('Verplaatst naar Vriezer.'), findsOneWidget);
    });

    testWidgets('quick Splitsen → nieuw stuk → POST split (server trekt af)',
        (tester) async {
      Map<String, dynamic>? body;
      final auth = _auth(MockClient((request) async {
        if (request.method == 'POST' &&
            request.url.path == '/stock/inventory/i1/split') {
          body = _bodyOf(request);
          return _json(201,
              _item(id: 'nieuw', customName: 'Kip', quantity: 0.25, unit: 'kg'));
        }
        if (request.url.path == '/stock/inventory') {
          return _json(200, [_item(id: 'i1', customName: 'Kip')]);
        }
        if (request.url.path == '/stock/locations') {
          return _json(200, [_location('loc-k', 'IJSKAST', 'Koelkast')]);
        }
        return _json(404, {});
      }));
      await tester.pumpWidget(_app(InventoryPage(auth: auth)));
      await tester.pumpAndSettle();

      // Quick-actie "Splitsen" → de splits-form.
      await tester.tap(find.widgetWithText(TextButton, 'Splitsen'));
      await tester.pumpAndSettle();
      expect(find.byType(SplitSheet), findsOneWidget);

      // Eén veld: het nieuwe stuk (van 1 kg).
      await tester.enterText(_field('Hoeveelheid nieuw item (van 1 kg)'), '0,25');

      await tester.tap(find.widgetWithText(FilledButton, 'Splitsen'));
      await tester.pumpAndSettle();

      // Default-doel = Inname → géén locationId in de body.
      expect(body, {
        'splitQuantity': 0.25,
        'splitUnit': 'kg',
      });
      expect(find.text('Gesplitst — nieuw item van 0,25 kg in Inname.'),
          findsOneWidget);
      expect(find.byType(SplitSheet), findsNothing);
    });

    testWidgets('quick Splitsen: lege velden → warning, géén call',
        (tester) async {
      var splitCalled = false;
      final auth = _auth(MockClient((request) async {
        if (request.method == 'POST' &&
            request.url.path == '/stock/inventory/i1/split') {
          splitCalled = true;
          return _json(201, _item(id: 'nieuw'));
        }
        if (request.url.path == '/stock/inventory') {
          return _json(200, [_item(id: 'i1', customName: 'Kip')]);
        }
        if (request.url.path == '/stock/locations') {
          return _json(200, [_location('loc-k', 'IJSKAST', 'Koelkast')]);
        }
        return _json(404, {});
      }));
      await tester.pumpWidget(_app(InventoryPage(auth: auth)));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'Splitsen'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Splitsen'));
      await tester.pumpAndSettle();

      expect(splitCalled, isFalse, reason: 'validatie vóór de call');
      expect(
          find.textContaining('Vul in hoeveel het nieuwe item is'),
          findsOneWidget);
      expect(find.byType(SplitSheet), findsOneWidget,
          reason: 'de form blijft open bij een ongeldige invoer');
    });
  });
}
