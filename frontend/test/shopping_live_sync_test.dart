import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/api_config.dart';
import 'package:frontend/core/data/sse_stream.dart';
import 'package:frontend/core/data/token_backend.dart';
import 'package:frontend/core/data/token_store.dart';
import 'package:frontend/features/shopping/models/shopping.dart';
import 'package:frontend/features/shopping/services/shopping_live_sync.dart';
import 'package:frontend/features/shopping/services/shopping_service.dart';

/// Gedragstests voor [ShoppingLiveSync] (API.md §11, v0.1.34) met een
/// **geïnjecteerde, controleerbare** event-bron (geen echte SSE):
///
/// - event-toepassing (upsert op id, remove, clear, reorder);
/// - reconnect-cyclus: na een drop **eerst volledige re-sync**
///   (`GET /planning/shoppinglist`), dan weer events (§11);
/// - **géén** reconnect-lus als de stream nooit geopend was.
///
/// De reconnect-backoff is 1 s (productie-waarde); de tests wachten
/// daardoor ~1,5 s per reconnect — acceptabel voor gedragstests.
void main() {
  setUp(() => ApiConfig.resetForTests());

  final ShoppingItem a = ShoppingItem(id: 'a', name: 'Melk', createdAt: '1');
  final ShoppingItem b = ShoppingItem(
      id: 'b', name: 'Eieren', checked: true, createdAt: '0');
  final ShoppingItem c = ShoppingItem(id: 'c', name: 'Kip', createdAt: '2');
  final ShoppingItem z = ShoppingItem(id: 'z', name: 'Zoet', createdAt: '3');

  /// Bouwt een [ShoppingService] rond een valse gateway; de `GET`-lijst
  /// levert steeds de (mutabele) "server-side" staat, telbaar via de
  /// closure [listCalls].
  ShoppingService buildService({
    required List<ShoppingItem> Function() serverItemsFn,
    required int Function() listCalls,
    bool failSecondList = false,
  }) {
    int calls = 0;
    final client = MockClient((request) async {
      calls++;
      listCalls();
      if (failSecondList && calls > 1) {
        return http.Response(
          jsonEncode({'code': 'INTERNAL', 'message': 'storing'}),
          500,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        jsonEncode({
          'items': [
            for (final i in serverItemsFn())
              {
                'id': i.id,
                'name': i.name,
                'checked': i.checked,
                'createdAt': i.createdAt,
              }
          ],
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    return ShoppingService(ApiClient(
        client: client, store: TokenStore(InMemoryTokenBackend())));
  }

  /// Even de event-loop draaien zodat toegevoegde frames ge-apply zijn.
  Future<void> pump() async {
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  }

  SseEvent ev(String name, Object? data) => SseEvent(
      event: name, data: data == null ? null : jsonEncode(data));

  group('event-toepassing', () {
    test('start laadt de lijst (ongevinkt eerst) en past events toe',
        () async {
      final service = buildService(
          serverItemsFn: () => [a, b], listCalls: () => 0);
      final controller = StreamController<SseEvent>();
      addTearDown(() async {
        await controller.close();
      });
      final sync = ShoppingLiveSync(service, eventsSource: () => controller.stream);
      addTearDown(sync.dispose);

      await sync.start();
      expect(sync.items.map((i) => i.id), ['a', 'b']); // b gecheckt → beneden

      // item-added → upsert (nieuw id = toevoegen).
      controller.add(ev('item-added', {'item': _jsonOf(c)}));
      await pump();
      expect(sync.items.map((i) => i.id), ['a', 'c', 'b']);

      // item-changed → upsert op id (a wordt gecheckt → zakt naar beneden).
      controller.add(ev('item-changed', {
        'item': {..._jsonOf(a), 'checked': true, 'checkedBy': 'u1'}
      }));
      await pump();
      expect(sync.items.map((i) => i.id), ['c', 'b', 'a']);
      expect(sync.items.last.checked, isTrue);
      expect(sync.items.last.checkedBy, 'u1');

      // item-removed → verwijderen op id.
      controller.add(ev('item-removed', {'id': 'b', 'name': 'Eieren'}));
      await pump();
      expect(sync.items.map((i) => i.id), ['c', 'a']);

      // pong → géén wijziging, géén crash.
      controller.add(ev('pong', <String, dynamic>{}));
      await pump();
      expect(sync.items.map((i) => i.id), ['c', 'a']);

      // list-cleared → leeg.
      controller.add(ev('list-cleared', <String, dynamic>{}));
      await pump();
      expect(sync.items, isEmpty);
    });

    test('item-added met zelfde id als bestaand item → vervangen, niet gedupeerd',
        () async {
      final service = buildService(
          serverItemsFn: () => [a], listCalls: () => 0);
      final controller = StreamController<SseEvent>();
      addTearDown(() async {
        await controller.close();
      });
      final sync = ShoppingLiveSync(service, eventsSource: () => controller.stream);
      addTearDown(sync.dispose);

      await sync.start();
      expect(sync.items, hasLength(1));

      controller.add(ev('item-added', {
        'item': {..._jsonOf(a), 'name': 'Melk (volvet)'}
      }));
      await pump();
      expect(sync.items, hasLength(1));
      expect(sync.items.single.name, 'Melk (volvet)');
    });
  });

  group('reconnect (§11: eerst re-sync, dan events)', () {
    test('drop na `connected` → na backoff re-sync + nieuwe stream', () async {
      var serverItems = [a];
      var listCalls = 0;
      final service = buildService(
          serverItemsFn: () => serverItems, listCalls: () => listCalls++);

      final first = StreamController<SseEvent>();
      final second = StreamController<SseEvent>();
      final queue = [first, second];
      // `close()` op een controller die NOOIT geluisterd was voltooit
      // nooit (on-drained single-subscription stream) → niet awaiten.
      addTearDown(() {
        unawaited(first.close());
        unawaited(second.close());
      });
      final sync = ShoppingLiveSync(
          service, eventsSource: () => queue.removeAt(0).stream);
      addTearDown(sync.dispose);

      await sync.start();
      expect(listCalls, 1); // de initiele re-sync

      // Stream 1: staat, één mutatie, dan dropt.
      first.add(ev('connected', null));
      first.add(ev('item-added', {'item': _jsonOf(c)}));
      await pump();
      expect(sync.items.map((i) => i.id), contains('c'));
      await first.close();
      await pump();

      // Na de backoff (1 s): re-sync (server staat is inmiddels [a, b, c])
      // + aansluiten op stream 2.
      serverItems = [a, b, c];
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      expect(listCalls, 2); // re-sync na de drop

      // Stream 2 is actief: een event van z wordt ge-apply.
      second.add(ev('item-added', {'item': _jsonOf(z)}));
      await pump();
      expect(sync.items.map((i) => i.id), contains('z'));
    });

    test('nooit verbonden → géén reconnect-lus (geen timer, geen calls)',
        () async {
      var listCalls = 0;
      final service = buildService(
          serverItemsFn: () => [a], listCalls: () => listCalls++);

      // De (eén en enige) stream doet géén `connected`-signaal en sluit
      // direct — bv. een 404/503 van de gateway in productie.
      final controller = StreamController<SseEvent>();
      addTearDown(() async {
        await controller.close();
      });
      final sync = ShoppingLiveSync(service, eventsSource: () => controller.stream);
      addTearDown(sync.dispose);

      await sync.start();
      expect(listCalls, 1);
      await controller.close();
      await pump();

      // Langer wachten dan de initiële backoff: géén tweede call mag
      // volgen (de lijst blijft bruikbaar, alleen de live-sync ontbreekt).
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      expect(listCalls, 1);
      expect(sync.items.map((i) => i.id), ['a']);
    });

    test('re-sync mislukt → oude staat blijft, opnieuw proberen met backoff',
        () async {
      var listCalls = 0;
      final service = buildService(
        serverItemsFn: () => [a],
        listCalls: () => listCalls++,
        failSecondList: true,
      );

      final first = StreamController<SseEvent>();
      final second = StreamController<SseEvent>();
      final queue = [first, second];
      // `close()` op een controller die NOOIT geluisterd was voltooit
      // nooit (on-drained single-subscription stream) → niet awaiten.
      addTearDown(() {
        unawaited(first.close());
        unawaited(second.close());
      });
      final sync = ShoppingLiveSync(
          service, eventsSource: () => queue.removeAt(0).stream);
      addTearDown(sync.dispose);

      await sync.start();
      expect(sync.items.map((i) => i.id), ['a']);

      first.add(ev('connected', null));
      await pump();
      await first.close(); // drop
      await pump();

      // Eerste reconnect-poging (1 s): de re-sync faalt (500) → staat
      // intact, stream 2 is nog NIEUW aangesloten (list-fout = early return).
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      expect(listCalls, 2);
      expect(sync.items.map((i) => i.id), ['a']);
      // `start()` heeft `first` benut; na de mislukte re-sync mag
      // `second` nog NIET zijn aangesloten (list-fout = early return
      // vóór de `_attach()`).
      expect(queue, hasLength(1));

      // Tweede poging (2 s backoff): opnieuw een re-sync — laat die nu
      // slagen via de zelfde failSecondList-regel niet meer: de 3e call
      // mag ook falen (de test toont alleen: opnieuw geprobeerd).
      await Future<void>.delayed(const Duration(milliseconds: 2500));
      expect(listCalls, 3); // opnieuw geprobeerd met de verdubbelde backoff
    });
  });
}

/// Volledig item-JSON (zoals §11 het stuurt in `{"item": …}`).
Map<String, dynamic> _jsonOf(ShoppingItem i) => {
      'id': i.id,
      'name': i.name,
      'checked': i.checked,
      'createdAt': i.createdAt,
    };
