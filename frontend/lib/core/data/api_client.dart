import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'api_config.dart';
import 'api_exception.dart';
import 'token_backend.dart';
import 'token_store.dart';

/// Eén centrale HTTP-laag voor alle API-calls (AGENTS.md: "API-calls alleen
/// via serviceklassen; server-URL uit één centrale ApiConfig").
///
/// Verantwoordelijkheden (API.md §2.2):
/// - stuurt op **elke** request `Authorization: Bearer <access>` +
///   `X-Refresh-Token: <refresh>` (als tokens aanwezig zijn),
/// - vangt de response-headers `X-Access-Token` / `X-Refresh-Token` af en
///   vervangt beide in de [TokenStore] (gateway-managed refresh — "de app
///   vervangt beide in zijn veilige opslag — geen extra call nodig"),
/// - vertaalt fouten naar [ApiException] (contract §1.1); bij 401 met een
///   sessie-code (SESSION_EXPIRED / SESSION_COMPROMISED / UNAUTHENTICATED)
///   wist de tokens en meldt de sessie als verloren via [onSessionLost].
class ApiClient {
  ApiClient({http.Client? client, TokenStore? store})
      : _client = client ?? http.Client(),
        _store = store ?? TokenStore(SecureTokenBackend());

  final http.Client _client;
  final TokenStore _store;

  /// Wordt aangeroepen bij 401 met een sessie-code — de app kan hierop
  /// naar het loginscherm.
  void Function(ApiException error)? onSessionLost;

  /// Intern marker-object: onderscheidt "call afgerond" van "geannuleerd"
  /// in de race van [call] met een [CancelSignal].
  static final Object _cancelled = Object();

  Future<TokenPair>? _tokensFuture;

  /// Ladt (en cacheert) de tokens; vóór de eerste [load] levert dit het
  /// lege paar.
  Future<TokenPair> get tokens {
    _tokensFuture ??= _store.load();
    return _tokensFuture!;
  }

  /// Vervangt de cached pair (rotatie/uitloggen) zonder extra read.
  void _setTokens(TokenPair pair) {
    _tokensFuture = Future.value(pair);
  }

  /// Verwijdert de opgeslagen tokens (logout) — zowel de veilige opslag als
  /// de cache, zodat de volgende call pas weer tokens meeneemt na een login.
  Future<void> clearTokens() async {
    await _store.clear();
    _setTokens(TokenPair.empty);
  }

  /// Een JSON-call: JSON-body → gedecodeerd resultaat (`Map`/`List`/`null`).
  /// [body] = JSON-encodable body (of `null`), [headers] = extra headers,
  /// [timeout] = per-call timeout (default 30s; lange calls zoals AI-
  /// receptgeneratie geven een grotere waarde expliciet mee),
  /// [cancel] = optioneel annuleersignaal: [CancelSignal.cancel] gooit
  /// [RequestCancelledException] in de wachtende caller (bv. de gebruiker
  /// drukt "Annuleer" tijdens een lange LLM-call).
  Future<dynamic> call(
    String method,
    String path, {
    Object? body,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    CancelSignal? cancel,
  }) async {
    final req = http.Request(method, ApiConfig.uriFor(path));
    req.headers.addAll(headers);
    req.headers['Content-Type'] = 'application/json; charset=utf-8';
    if (body != null) {
      req.body = jsonEncode(body);
    }
    if (cancel == null) {
      final response = await _send(req, timeout: timeout);
      return _decode(response.body);
    }
    // Race: response of annulering. Wie wint, bepaalt het resultaat.
    // (De onderliggende socket-call mag daarna nog uitdraaien — het
    // resultaat wordt dan gewoon genegeerd; de UI wacht niet meer.)
    final sent = _send(req, timeout: timeout);
    // De verlies-branche van de race mag geen unhandled error worden
    // als de call na annulering toch nog met een fout uitdraait;
    // de dummy-response wordt genegeerd (de race is al beslist).
    sent.catchError((Object _) => http.Response('', 500));
    final Object result = await Future.any<Object>([
      sent.then<Object>((r) => r),
      cancel.cancelled.then<Object>((_) => _cancelled),
    ]);
    if (identical(result, _cancelled)) {
      throw const RequestCancelledException();
    }
    return _decode((result as http.Response).body);
  }

  /// Multipart-upload (API.md §7 `POST /files`): één `file`-part +
  /// form-velden (bv. `scope`). De response wordt JSON-gedecodeerd, net
  /// zoals [call]. [timeout] is groter dan de JSON-default: uploads
  /// (tot 8 MB) duuren op een trage verbinding langer.
  Future<dynamic> upload(
    String path, {
    required List<int> fileBytes,
    required String filename,
    required String contentType,
    Map<String, String> fields = const {},
    Duration timeout = const Duration(seconds: 60),
  }) async {
    final req = http.MultipartRequest('POST', ApiConfig.uriFor(path));
    req.fields.addAll(fields);
    req.files.add(http.MultipartFile.fromBytes(
      'file',
      fileBytes,
      filename: filename,
      contentType: http.MediaType.parse(contentType),
    ));
    final response = await _send(req, timeout: timeout);
    return _decode(response.body);
  }

  /// Open een lange GET (SSE, API.md §11) **zonder** de body te
  /// bufferen: levert de [http.StreamedResponse] op zodat de caller
  /// [http.StreamedResponse.stream] zelf, frame-voor-frame, verwerkt.
  ///
  /// Zelfde token-injectie (API.md §2.2) als [call]; géén response-
  /// timeout — een event-stream moet moeiteloos open blijven (de
  /// gateway heeft die route expres zonder timeout, API.md §10).
  /// [headers] = extra request-headers (bv. `Accept`).
  Future<http.StreamedResponse> openStream(
    String path, {
    Map<String, String> headers = const {},
  }) async {
    final req = http.Request('GET', ApiConfig.uriFor(path));
    req.headers.addAll(headers);
    final pair = await tokens;
    if (pair.hasTokens) {
      req.headers['Authorization'] = 'Bearer ${pair.accessToken}';
      req.headers['X-Refresh-Token'] = pair.refreshToken!;
    }
    try {
      return await _client.send(req);
    } on SocketException catch (e) {
      throw NetworkException(e);
    }
  }

  /// Ruwe response-bytes van een 2xx-call — voor binaire payloads zoals
  /// afbeeldingen (`GET /files/{path…}`). De bytes komen **ongedecodeerd**
  /// uit de stream; JSON-parsing zou de binaire data corrupt maken.
  Future<Uint8List> getBytes(String path) async {
    final req = http.Request('GET', ApiConfig.uriFor(path));
    final response = await _send(req);
    return Uint8List.fromList(response.bodyBytes);
  }

  /// Token-injectie (API.md §2.2) + verzending + rotatie-afvang +
  /// contractfout-omzetting (§1.1). Deelbare basis van [call]/[upload]/
  /// [getBytes]: publieke endpoints (register/login) hebben gewoon géén
  /// tokens — dat is correct.
  Future<http.Response> _send(http.BaseRequest req,
      {Duration timeout = const Duration(seconds: 30)}) async {
    final pair = await tokens;
    if (pair.hasTokens) {
      req.headers['Authorization'] = 'Bearer ${pair.accessToken}';
      req.headers['X-Refresh-Token'] = pair.refreshToken!;
    }

    final http.StreamedResponse streamed;
    try {
      streamed = await _client.send(req).timeout(timeout);
    } on SocketException catch (e) {
      throw NetworkException(e);
    } on TimeoutException {
      throw const NetworkException('timeout');
    }

    final response = await http.Response.fromStream(streamed);

    // Rotatie afvangen (gateway §2.2): beide vervangen in één stap.
    final newAccess = response.headers['x-access-token'] ??
        response.headers['X-Access-Token'];
    final newRefresh = response.headers['x-refresh-token'] ??
        response.headers['X-Refresh-Token'];
    if (newAccess != null && newRefresh != null) {
      await _store
          .save(TokenPair(accessToken: newAccess, refreshToken: newRefresh));
      _setTokens(TokenPair(accessToken: newAccess, refreshToken: newRefresh));
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      // Login/switch/createHousehold returnen de nieuwe token-pair in het
      // **body** (er waren nog geen oude tokens om te rotateren → geen
      // headers). Die paar moet net zo goed in de store terechtkomen,
      // anders heeft de opvolgende call (bv. "huis aanmaken") geen token.
      final decoded = _decode(response.body);
      if (decoded is Map<String, dynamic> &&
          decoded['accessToken'] is String &&
          decoded['refreshToken'] is String) {
        final bodyPair = TokenPair(
          accessToken: decoded['accessToken'] as String,
          refreshToken: decoded['refreshToken'] as String,
        );
        await _store.save(bodyPair);
        _setTokens(bodyPair);
      }
      return response;
    }

    final apiError = ApiException.tryParse(response.statusCode, response.body);
    final error = apiError ??
        ApiException(
          status: response.statusCode,
          code: 'UNKNOWN',
          message: 'Onverwacht antwoord (HTTP ${response.statusCode}).',
        );

    // 401 met een sessie-code + er waren tokens → sessie verdwenen.
    if (response.statusCode == 401 &&
        pair.hasTokens &&
        const {'SESSION_EXPIRED', 'SESSION_COMPROMISED', 'UNAUTHENTICATED'}
            .contains(error.code)) {
      await _store.clear();
      _setTokens(TokenPair.empty);
      onSessionLost?.call(error);
    }
    throw error;
  }

  dynamic _decode(String body) {
    if (body.isEmpty) return null;
    try {
      return jsonDecode(body);
    } catch (_) {
      return body;
    }
  }
}

/// Annuleer-signaal voor een lopende [ApiClient.call].
///
/// [cancel] roepen maakt de wachtende caller direct vast: die gooit
/// [RequestCancelledException]. De netwerk-laatte van de call zelf
/// mag daarna nog uitdraaien — het resultaat wordt genegeerd, maar de
/// UI (bv. de AI-receptensheet) wacht er niet langer op.
class CancelSignal {
  final _done = Completer<void>();

  bool get isCancelled => _done.isCompleted;

  void cancel() {
    if (!_done.isCompleted) _done.complete();
  }

  Future<void> get cancelled => _done.future;
}

/// Gegooid in de caller van een [ApiClient.call] die geannuleerd werd
/// via [CancelSignal.cancel] — de gebruiker koos expliciet "Annuleer",
/// dus de UI toont géén foutmelding.
class RequestCancelledException implements Exception {
  const RequestCancelledException();

  @override
  String toString() => 'Request geannuleerd';
}
