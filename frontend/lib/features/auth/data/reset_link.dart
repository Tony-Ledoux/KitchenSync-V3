import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

/// Deep-link toestand (API.md §3, v0.1.4 "Wachtwoord vergeten").
///
/// Als de gebruiker op de reset-link uit de e-mail klikt — web: de URL,
/// Android: een intent via `app_links` — dan bevat [token] de reset-token.
///
/// [MyApp] observeert dit: token aanwezig → het reset-scherm toont
/// (onafhankelijk van de inlogstatus). [clear] wordt na succes óf
/// annuleren aangeroepen, waarna de app terugvalt op de normale routing.
class ResetLink extends ChangeNotifier {
  String? _token;

  /// `null` = géén actieve reset-link.
  String? get token => _token;

  /// Een nieuwe link binnen (web-URL bij opstart of Android intent).
  void open(String? token) {
    final normalized = (token ?? '').trim();
    _token = normalized.isEmpty ? null : normalized;
    notifyListeners();
  }

  /// De link is verbruikt (reset geslaagd) of door de gebruiker geannuleerd.
  void clear() {
    if (_token == null) return;
    _token = null;
    notifyListeners();
  }

  // ── Deep-link bronnen per platform ────────────────────────────────────

  /// Registreert de deep-linkbronnen per platform (API.md v0.1.4):
  /// - **Web**: leest `Uri.base` (window.location.href) — geen plugin nodig;
  /// - **Native (Android/iOS)**: `app_links` (initial + lopende intenten).
  /// In beide gevallen wordt de token uit `…/reset-password/{token}` gehaald
  /// en aan [link] doorgegeven.
  static void initDeepLinks(ResetLink link) {
    if (kIsWeb) {
      final token = tokenFromUri(Uri.base);
      if (token != null) link.open(token);
    } else {
      _listenNativeLinks(link);
    }
  }

  static void _listenNativeLinks(ResetLink link) {
    final appLinks = AppLinks();
    // Initial link (app opgestart vanuit de e-mailapp).
    appLinks.getInitialLink().then((uri) {
      final token = tokenFromUri(uri);
      if (token != null) link.open(token);
    });
    // Links tijdens de app-leven (user klikt op de link met de app al open).
    appLinks.uriLinkStream.listen((uri) {
      final token = tokenFromUri(uri);
      if (token != null) link.open(token);
    });
  }

  /// De reset-token uit een URI (`…/reset-password/{token}`), host-agnostisch.
  static String? tokenFromUri(Uri? uri) {
    if (uri == null) return null;
    final fromPath = _tokenFromPath(uri.path);
    if (fromPath != null) return fromPath;
    // Fallback: token als query-param (`…?token=…`).
    return uri.queryParameters['token'];
  }

  static String? _tokenFromPath(String? path) {
    if (path == null) return null;
    final match = RegExp(r'(^|/)reset-password/([^/?#]+)').firstMatch(path);
    return match?.group(2);
  }
}
