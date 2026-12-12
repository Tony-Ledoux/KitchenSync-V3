import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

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
  /// [body] = JSON-encodable body (of `null`), [headers] = extra headers.
  Future<dynamic> call(
    String method,
    String path, {
    Object? body,
    Map<String, String> headers = const {},
  }) async {
    final url = ApiConfig.uriFor(path);
    final req = http.Request(method, url);
    req.headers.addAll(headers);
    req.headers['Content-Type'] = 'application/json; charset=utf-8';
    if (body != null) {
      req.body = jsonEncode(body);
    }

    // Tokens mee (API.md §2.2) — publieke endpoints (register/login) hebben
    // ze gewoon niet; dat is correct.
    final pair = await tokens;
    if (pair.hasTokens) {
      req.headers['Authorization'] = 'Bearer ${pair.accessToken}';
      req.headers['X-Refresh-Token'] = pair.refreshToken!;
    }

    final http.StreamedResponse streamed;
    try {
      streamed = await _client.send(req).timeout(const Duration(seconds: 30));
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
      await _store.save(TokenPair(accessToken: newAccess, refreshToken: newRefresh));
      _setTokens(TokenPair(accessToken: newAccess, refreshToken: newRefresh));
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final decoded = _decode(response.body);
      // Login/switch/createHousehold returnen de nieuwe token-pair in het
      // **body** (er waren nog geen oude tokens om te rotateren → geen
      // headers). Die paar moet net zo goed in de store terechtkomen, anders
      // heeft de opvolgende call (bv. "huis aanmaken") geen token → 401.
      if (decoded is Map<String, dynamic> &&
          decoded['accessToken'] is String &&
          decoded['refreshToken'] is String) {
        final pair = TokenPair(
          accessToken: decoded['accessToken'] as String,
          refreshToken: decoded['refreshToken'] as String,
        );
        await _store.save(pair);
        _setTokens(pair);
      }
      return decoded;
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
