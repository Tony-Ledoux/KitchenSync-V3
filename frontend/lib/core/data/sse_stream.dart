import 'dart:async';
import 'dart:convert';

import 'api_client.dart';
import 'api_exception.dart';

/// Event-naam van het client-signaal dat [SseClient] als éérste frame
/// levert (de stream is geopend, 200). Niét uit het §11-contract.
const String connectedEvent = 'connected';

/// Eén geanalyseerd SSE-frame (API.md §11): [event] = de naam
/// (`item-added`, `item-changed`, `item-removed`, `list-cleared`, `pong`)
/// en [data] = de ruwe JSON-tekst (of `null` als er géén `data:` was).
class SseEvent {
  const SseEvent({required this.event, this.data});

  final String event;

  /// Ruwe `data`-tekst (JSON-string bij de boodschappen-events, §11).
  final String? data;

  /// [data] als JSON-object — `null` als afwezig of geen object (bv.
  /// de `pong`/`list-cleared` leeg-frames zijn wél objecten: `{}`).
  Map<String, dynamic>? get dataJson {
    final raw = data;
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  @override
  String toString() => 'SseEvent($event, $data)';
}

/// Incrementele parser voor de `text/event-stream`-vorm (W3C SSE, de vorm
/// die Spring's `SseEmitter` produceert en API.md §11 contracteert):
///
/// ```
/// event: item-added
/// data: {"item": {…}}
///
/// ```
///
/// - een **lege regel** sluit het frame af (dan levert [feed] het [SseEvent]);
/// - `event:` zet de naam; `data:` voegt data toe (meerdere `data:`-regels
///   worden met een newline samengevoegd, conform de spec);
/// - regels die met `:` beginnen zijn commentaar (genegeerd);
/// - `id:`/`retry:` gebruikt de app niet (API.md §11 gebruikt alleen
///   `event`/`data`).
class SseParser {
  String? _event;
  final StringBuffer _data = StringBuffer();

  bool get _pending => _event != null || _data.isNotEmpty;

  /// Verwerk één regel; levert het [SseEvent] op wanneer het frame
  /// compleet is (een lege regel), anders `null`.
  SseEvent? feed(String line) {
    if (line.isEmpty) {
      if (!_pending) return null;
      final event = _event ?? 'message';
      final data = _data.isEmpty ? null : _data.toString();
      _event = null;
      _data.clear();
      return SseEvent(event: event, data: data);
    }
    if (line.startsWith(':')) {
      // Commentaar / keep-alive — genegeerd.
      return null;
    }
    final sep = line.indexOf(':');
    final field = sep == -1 ? line : line.substring(0, sep);
    var value = sep == -1 ? '' : line.substring(sep + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    switch (field) {
      case 'event':
        _event = value;
      case 'data':
        if (_data.isNotEmpty) _data.write('\n');
        _data.write(value);
      default:
        // `id`, `retry` en onbekende fields — de app gebruikt ze niet.
        break;
    }
    return null;
  }

  /// Het event dat nog open stond bij het einde van de stream (geen
  /// afsluitende lege regel). `null` als er niets hangt.
  SseEvent? flush() {
    if (!_pending) return null;
    final event = _event ?? 'message';
    final data = _data.isEmpty ? null : _data.toString();
    _event = null;
    _data.clear();
    return SseEvent(event: event, data: data);
  }
}

/// Minimaal client voor een `text/event-stream`-GET (API.md §11): opent
/// de stream via [ApiClient.openStream] (zelfde token-injectie als de
/// overige calls) en vertaalt de byte-stream in [SseEvent]-frames.
///
/// De stream **sluit** wanneer de verbinding eindigt (server-sloot, fout,
/// of een niet-200 respons). Herstel — eerst `GET …/shoppinglist` voor
/// de volledige staat, dan weer events (§11) — is verantwoordelijkheid van
/// de consument (de live-sync-controller), niet van deze laag.
class SseClient {
  SseClient(this._api);

  final ApiClient _api;

  /// Open [path] als event-stream en lever de geanalyseerde frames.
  ///
  /// Het **eerste** frame is altijd het client-signaal
  /// [connectedEvent] (`event: connected`) — de respons was 200 en de
  /// stream staat; niet onderdeel van het §11-contract (de consument
  /// mag het negeren; [SseClient] erop hangende controllers gebruiken
  /// het om te weten of gered-connecten zin heeft).
  ///
  /// Bij een niet-200 respons gooit dit een [ApiException] (het contract-
  /// formaat uit §1.1 als de body die heeft; bv. een 401 = sessie
  /// verlopen → de app gaat naar het loginscherm).
  Stream<SseEvent> open(String path) async* {
    final response = await _api
        .openStream(path, headers: const {'Accept': 'text/event-stream'});
    final status = response.statusCode;
    if (status < 200 || status >= 300) {
      final body = await response.stream.bytesToString().catchError((_) => '');
      throw ApiException.tryParse(status, body) ??
          ApiException(
            status: status,
            code: 'UNKNOWN',
            message: 'Live-updates niet beschikbaar (HTTP $status).',
          );
    }
    yield const SseEvent(event: connectedEvent, data: null);
    final parser = SseParser();
    // Byte-stukken → UTF-8 → regels. `Utf8Decoder().bind` doet de
    // incrementele decode correct (buffert een multibyte-teken dat op een
    // chunk-grens wordt gesplitst); `LineSplitter().bind` splitst daarna
    // op `\n` / `\r\n` / `\r`. Een lege regel sluit het frame af
    // (zie [SseParser]).
    final lineStream = const LineSplitter()
        .bind(const Utf8Decoder().bind(response.stream));
    await for (final line in lineStream) {
      final event = parser.feed(line);
      if (event != null) yield event;
    }
    final last = parser.flush();
    if (last != null) yield last;
  }
}
