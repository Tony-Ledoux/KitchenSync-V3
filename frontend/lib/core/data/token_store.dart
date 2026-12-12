import 'token_backend.dart';

/// De token-pair uit `docs/API.md` §2 (access + refresh), samen opgeslagen
/// en samen vervangen. De gateway roteert de pair via response-headers
/// (X-Access-Token / X-Refresh-Token) — de app vervangt beide in één stap
/// (§2.2: "De app vervangt beide in zijn veilige opslag — geen extra call nodig").
class TokenPair {
  const TokenPair({this.accessToken, this.refreshToken});

  final String? accessToken;
  final String? refreshToken;

  bool get hasTokens => accessToken != null && refreshToken != null;

  static const TokenPair empty = TokenPair();
}

/// Centrale opslag van de token-pair (API.md §2). Één plek leest/schrijft de
/// tokens, zodat rotatie en uitloggen nooit halfslomping over de app spreiden.
class TokenStore {
  TokenStore(this._backend);

  static const String _accessKey = 'kitchensync.accessToken';
  static const String _refreshKey = 'kitchensync.refreshToken';

  final TokenBackend _backend;

  Future<TokenPair> load() async {
    final access = await _backend.read(_accessKey);
    final refresh = await _backend.read(_refreshKey);
    if (access == null || refresh == null) return TokenPair.empty;
    return TokenPair(accessToken: access, refreshToken: refresh);
  }

  Future<void> save(TokenPair pair) async {
    await _backend.write(_accessKey, pair.accessToken!);
    await _backend.write(_refreshKey, pair.refreshToken!);
  }

  Future<void> clear() async {
    await _backend.delete(_accessKey);
    await _backend.delete(_refreshKey);
  }
}
