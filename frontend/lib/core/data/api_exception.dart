import 'dart:convert';

/// Fouten van de API, in het contractformaat uit `docs/API.md` §1.1:
/// `{code, message, details?}`.
class ApiException implements Exception {
  const ApiException({
    required this.status,
    required this.code,
    required this.message,
    this.details,
  });

  /// HTTP-status (bijv. 409, 429, 401).
  final int status;

  /// Contract-code (bijv. `CONFLICT`, `SESSION_EXPIRED`, `UNAUTHENTICATED`).
  final String code;

  /// Nederlandse, app-toonbare melding (API.md §1: taal = Nederlands).
  final String message;

  /// Optionele veldspecifieke context (bijv. `VALIDATION_ERROR`).
  final Map<String, dynamic>? details;

  /// Bouwt een [ApiException] uit een response-body (of geeft `null` terug
  /// als de body niet in het contractvormat zit — dan toont de caller zijn
  /// eigen valback-melding).
  static ApiException? tryParse(int status, String? body) {
    if (body == null || body.isEmpty) return null;
    try {
      final dynamic decoded = jsonDecode(body);
      if (decoded is Map && decoded['code'] is String) {
        return ApiException(
          status: status,
          code: decoded['code'] as String,
          message: decoded['message'] as String? ?? 'Onbekende fout.',
          details: decoded['details'] is Map
              ? (decoded['details'] as Map).cast<String, dynamic>()
              : null,
        );
      }
    } catch (_) {
      // Geen JSON — geen contractvormat.
    }
    return null;
  }

  @override
  String toString() => 'ApiException($status, $code): $message';
}

/// De gateway is niet bereikbaar (stack draait niet, netwerk weg, …).
class NetworkException implements Exception {
  const NetworkException(this.cause);

  final Object cause;

  String get message =>
      'Gateway niet bereikbaar. Draait de stack? (infra/docker compose up)';

  @override
  String toString() => 'NetworkException: $message';
}

/// Fout-melding helper: toont de Nederlandse API-fout (API.md §1.1) —
/// bij een onbekende exception een valback per situatie.
///
/// De app-brede eenheid voor het herhaalde
/// `if (e is ApiException) return e.message; if (e is NetworkException) …`-
/// patroon (alle pagina's en sheets).
String errorMessage(Object e,
    {String fallback = 'Iets ging mis. Probeer het opnieuw.'}) {
  if (e is ApiException) return e.message;
  if (e is NetworkException) return e.message;
  if (e is String) return e;
  return fallback;
}
