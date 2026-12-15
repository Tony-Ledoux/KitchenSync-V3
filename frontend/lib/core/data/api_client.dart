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
  /// receptgeneratie geven een grotere waarde expliciet mee).
  Future<dynamic> call(
    String method,
    String path, {
    Object? body,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final req = http.Request(method, ApiConfig.uriFor(path));
    req.headers.addAll(headers);
    req.headers['Content-Type'] = 'application/json; charset=utf-8';
    if (body != null) {
      req.body = jsonEncode(body);
    }
    final response = await _send(req, timeout: timeout);
    return _decode(response.body);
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
