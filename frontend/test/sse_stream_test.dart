import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/data/sse_stream.dart';
import 'package:frontend/core/data/token_backend.dart';
import 'package:frontend/core/data/token_store.dart';

/// Tests voor de eerste SSE-laag in de app (API.md §11, v0.1.34):
/// [SseParser] (de incrementele `event:`/`data:`-frame-analyse) en
/// [SseClient] (de `text/event-stream`-GET via [ApiClient.openStream]).
///
/// Zelfde harness als de overige data-tests: [MockClient] als valse
/// gateway + in-memory [TokenStore] (geen platform-plugins).
void main() {
  group('SseParser', () {
    test('één frame (event + data + lege regel) → één SseEvent', () {
      final parser = SseParser();
      expect(parser.feed('event: item-added'), isNull);
      expect(parser.feed('data: {"item":{"id":"a"}}'), isNull);
      final event = parser.feed(''); // lege regel sluit het frame af.
      expect(event, isNotNull);
      expect(event!.event, 'item-added');
      expect(event.data, '{"item":{"id":"a"}}');
      expect(event.dataJson?['item']['id'], 'a');
    });

    test('data ontbreekt (pong) → data null, eventnaam wel', () {
      final parser = SseParser();
      expect(parser.feed('event: pong'), isNull);
      final event = parser.feed('');
      expect(event!.event, 'pong');
      expect(event.data, isNull);
    });

    test('meerdere data-regels worden met een newline samengevoegd', () {
      final parser = SseParser();
      parser.feed('event: item-added');
      parser.feed('data: {"a":1');
      parser.feed('data: ,"b":2}');
      final event = parser.feed('');
      // Spec (W3C SSE): meerdere `data`-regels → samengevoegd met `\n`.
      expect(event!.data, '{"a":1\n,"b":2}');
    });

    test('commentaar-regels (beginnetje `:`) worden genegeerd', () {
      final parser = SseParser();
      expect(parser.feed(': keep-alive'), isNull);
      expect(parser.feed('event: pong'), isNull);
      final event = parser.feed('');
      expect(event!.event, 'pong');
      expect(event.data, isNull);
    });

    test('flush levert een half frame op bij einde stream (geen afsluitregel)',
        () {
      final parser = SseParser();
      parser.feed('event: item-removed');
      parser.feed('data: {"id":"x"}');
      // géén afsluitende lege regel vóór het einde van de stream.
      final event = parser.flush();
      expect(event!.event, 'item-removed');
      expect(event.dataJson?['id'], 'x');
    });

    test('flush zonder openstaand frame → null', () {
      final parser = SseParser();
      expect(parser.flush(), isNull);
    });

    test('dataJson: niet-JSON → null (niet crashen)', () {
      final parser = SseParser();
      parser.feed('event: weird');
      parser.feed('data: geen json {');
      final event = parser.feed('');
      expect(event!.event, 'weird');
      expect(event.dataJson, isNull);
    });

    test('dataJson: een JSON-lijst (geen object) → null', () {
      final parser = SseParser();
      parser.feed('event: weird');
      parser.feed('data: [1,2,3]');
      final event = parser.feed('');
      expect(event!.dataJson, isNull);
    });
  });

  group('SseClient', () {
    // Één ApiClient per test (verse [ApiClient] → verse token-cache), zoals
    // de overige data-tests een verse client per case aanmaken.
    ApiClient api(http.Client client) => ApiClient(
        client: client, store: TokenStore(InMemoryTokenBackend()));

    test('levert eerst `connected`, dan de ge-parse frames', () async {
      final sseBody =
          'event: item-added\n'
          'data: {"item":{"id":"a","name":"melk"}}\n'
          '\n'
          'event: pong\n'
          'data: {}\n'
          '\n';
      final client = MockClient((request) async {
        return http.Response(
          sseBody,
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      });
      final events =
          await SseClient(api(client)).open('/x/events').toList();
      expect(events, hasLength(3));
      // Eerste frame = het client-signaal (niet uit het §11-contract).
      expect(events.first.event, 'connected');
      expect(events[1].event, 'item-added');
      expect(events[1].dataJson?['item']['name'], 'melk');
      expect(events[2].event, 'pong');
      expect(events[2].dataJson, isNotNull);
    });

    test('stream met een onvolledig slot-frame (flush) levert die alsnog op',
        () async {
      // Geen afsluitende lege regel achter het laatste frame.
      final sseBody =
          'event: item-removed\n'
          'data: {"id":"a","name":"melk"}';
      final client = MockClient((request) async {
        return http.Response(
          sseBody,
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      });
      final events =
          await SseClient(api(client)).open('/x/events').toList();
      // connected + het via flush opgepikte slot-frame.
      expect(events, hasLength(2));
      expect(events.last.event, 'item-removed');
      expect(events.last.dataJson?['id'], 'a');
    });

    test('niet-200 → ApiException in het contractformaat (§1.1)', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode(
              {'code': 'SESSION_EXPIRED', 'message': 'Sessie is verlopen.'}),
          401,
          headers: {'content-type': 'application/json'},
        );
      });
      await expectLater(
        SseClient(api(client)).open('/x/events').toList(),
        throwsA(isA<ApiException>()
            .having((e) => e.code, 'code', 'SESSION_EXPIRED')
            .having((e) => e.status, 'status', 401)),
      );
    });
  });
}
