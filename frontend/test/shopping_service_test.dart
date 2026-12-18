import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/api_config.dart';
import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/data/token_backend.dart';
import 'package:frontend/core/data/token_store.dart';
import 'package:frontend/features/shopping/services/shopping_service.dart';

/// Tests voor [ShoppingService] (API.md §5, v0.1.34): de route/verbodies
/// kloppen met het contract (method, path, body-velden), en de responses
/// worden correct geparst. Zelfde harness als de overige data-tests:
/// [MockClient] als valse gateway + in-memory [TokenStore].
void main() {
  late ShoppingService service;
  late List<http.BaseRequest> requests;

  /// De JSON-body van de laatst opgenomen request (ApiClient stuurt
  /// `http.Request`, dat wél een `body`-getter heeft).
  Map<String, dynamic> lastBody() =>
      jsonDecode((requests.last as http.Request).body);

  /// Valse gateway: [route] per request; onbekend → 404-contract.
  void mock(
      FutureOr<http.Response?> Function(http.BaseRequest request) route) {
    final client = MockClient((request) async {
      requests.add(request);
      final response = await route(request);
      if (response != null) return response;
      return http.Response(
        jsonEncode({'code': 'NOT_FOUND', 'message': 'Onbekend.'}),
        404,
        headers: {'content-type': 'application/json'},
      );
    });
    service = ShoppingService(ApiClient(
        client: client, store: TokenStore(InMemoryTokenBackend())));
  }

  http.Response json(int status, Object body) => http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json'},
      );

  setUp(() {
    ApiConfig.resetForTests();
    requests = [];
  });

  group('lijst (CRUD)', () {
    test('list() parseert de items-array', () async {
      mock((request) async => json(200, {
        'items': [
          {'id': 'a', 'name': 'Melk', 'checked': false},
          {'id': 'b', 'name': 'Eieren', 'quantity': 12, 'unit': 'stuks'},
        ],
      }));
      final items = await service.list();
      expect(requests.single.url.path, '/planning/shoppinglist');
      expect(requests.single.method, 'GET');
      expect(items, hasLength(2));
      expect(items[0].id, 'a');
      expect(items[1].quantity, 12);
      expect(items[1].unit, 'stuks');
    });

    test('create() stuurt {name} zonder amount-velden wanneer er geen aantal is',
        () async {
      mock((request) async => json(201,
          {'id': 'n1', 'name': 'Brood', 'checked': false, 'addedBy': 'u1'}));
      final item = await service.create('Brood');
      expect(requests.single.method, 'POST');
      expect(lastBody(), {'name': 'Brood'});
      expect(item.id, 'n1');
      expect(item.addedBy, 'u1');
    });

    test('create() stuurt aantal + eenheid samen (ze gaan samen, §5)',
        () async {
      mock((request) async => json(201, {
        'id': 'n2',
        'name': 'Kip',
        'quantity': 0.75,
        'unit': 'kg'
      }));
      final item = await service.create('Kip', quantity: 0.75, unit: 'kg');
      expect(lastBody()['quantity'], 0.75);
      expect(lastBody()['unit'], 'kg');
      expect(item.quantity, 0.75);
      expect(item.unit, 'kg');
    });

    test('patch() stuurt alleen de meegegeven velden (partial, §5)', () async {
      mock((request) async => json(200,
          {'id': 'a', 'name': 'Melk', 'checked': true, 'checkedBy': 'u1'}));
      await service.patch('a', checked: true);
      expect(requests.single.method, 'PATCH');
      expect(requests.single.url.path, '/planning/shoppinglist/a');
      expect(lastBody(), {'checked': true});
    });

    test('remove() = DELETE …/{id}', () async {
      mock((request) async => http.Response('', 204));
      await service.remove('a');
      expect(requests.single.method, 'DELETE');
      expect(requests.single.url.path, '/planning/shoppinglist/a');
    });

    test('clearAll() = DELETE /planning/shoppinglist (idempotent, §5)',
        () async {
      mock((request) async => http.Response('', 204));
      await service.clearAll();
      expect(requests.single.method, 'DELETE');
      expect(requests.single.url.path, '/planning/shoppinglist');
    });

    test('server-400 (aantal zonder eenheid) komt door als ApiException',
        () async {
      mock((request) async => json(400, {
        'code': 'VALIDATION_ERROR',
        'message': 'Een aantal heeft een eenheid nodig.',
        'details': {'field': 'unit'}
      }));
      await expectLater(
        service.create('Kip', quantity: 1),
        throwsA(isA<ApiException>()
            .having((e) => e.code, 'code', 'VALIDATION_ERROR')
            .having((e) => e.status, 'status', 400)),
      );
    });
  });

  group('missing-items', () {
    test('missingItems() zonder from → default-routepad', () async {
      mock((request) async => json(200, {
        'from': '2026-12-21',
        'mealsCount': 2,
        'items': [
          {'name': 'Kip', 'quantity': 1, 'unit': 'kg'},
        ],
        'unavailable': false,
      }));
      final missing = await service.missingItems();
      expect(requests.single.url.path, '/planning/missing-items');
      expect(missing.mealsCount, 2);
      expect(missing.items.single.name, 'Kip');
    });

    test('missingItems(from:) encodeert de from-parameter', () async {
      mock((request) async => json(200, {
        'from': '2026-12-28',
        'mealsCount': 0,
        'items': <dynamic>[],
        'unavailable': false,
      }));
      await service.missingItems(from: '2026-12-28');
      expect(requests.single.url.queryParameters, {'from': '2026-12-28'});
    });

    test('fromMissing() stuurt optioneel {from} en parseert {added,skipped}',
        () async {
      mock((request) async => json(200, {
        'added': [
          {'id': 'm1', 'name': 'Kip'},
        ],
        'skipped': 1,
      }));
      final result = await service.fromMissing(from: '2026-12-28');
      expect(requests.single.method, 'POST');
      expect(
        requests.single.url.path,
        '/planning/shoppinglist/from-missing',
      );
      expect(lastBody(), {'from': '2026-12-28'});
      expect(result.added, hasLength(1));
      expect(result.skipped, 1);
    });

    test('fromMissing() zonder from → lege body (server-default, §5)',
        () async {
      mock((request) async => json(200, {'added': <dynamic>[], 'skipped': 0}));
      await service.fromMissing();
      expect(lastBody(), <String, dynamic>{});
    });
  });

  group('events', () {
    test('events() = de SSE-route (GET, §11)', () async {
      // De stream zelf is gedekt in sse_stream_test.dart; hier alleen
      // de pad-/verbinding-check (eerste frame = `connected`-signaal).
      mock((request) async => http.Response(
            'event: pong\ndata: {}\n\n',
            200,
            headers: {'content-type': 'text/event-stream'},
          ));
      final events = await service.events().toList();
      expect(requests.single.url.path, '/planning/shoppinglist/events');
      expect(events.map((e) => e.event), ['connected', 'pong']);
    });
  });
}
