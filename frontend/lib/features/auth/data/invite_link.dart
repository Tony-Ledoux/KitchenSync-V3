import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

/// Deep-link toestand (API.md §3, v0.1.17 "Uitnodigingsacceptatie").
///
/// Als de gebruiker op de uitnodigingslink uit de e-mail klikt — web: de
/// URL, Android: een intent via `app_links` — dan bevat [token] de
/// uitnodigingstoken (zelfde machtigingsvorm als de 6-cijferige code in
/// de app, Instellingen → "Ik heb een uitnodiging").
///
/// [MyApp] observeert dit: token aanwezig → [InvitePage] toont
/// (vóór de sessie-routing). Niet ingelogd? De page **halt**: eerst
/// inloggen/registreren, dan de link nogmaals volgen — de acceptatie is
/// geauthenticeerd en de server maakt géén account aan. [clear] wordt na
/// succes óf annuleren aangeroepen, waarna de app terugvalt op de
/// normale routing.
class InviteLink extends ChangeNotifier {
  String? _token;

  /// `null` = géén actieve uitnodigingslink.
  String? get token => _token;

  /// Een nieuwe link binnen (web-URL bij opstart of Android intent).
  void open(String? token) {
    final normalized = (token ?? '').trim();
    _token = normalized.isEmpty ? null : normalized;
    notifyListeners();
  }

  /// De link is verbruikt (uitnodiging geaccepteerd) of geannuleerd.
  void clear() {
    if (_token == null) return;
    _token = null;
    notifyListeners();
  }

  // ── Deep-link bronnen per platform ────────────────────────────────────

  /// Registreert de deep-linkbronnen per platform (v0.1.17, zelfde
  /// aanpak als de reset- en e-mailverificatielinks):
  /// - **Web**: leest `Uri.base` (window.location.href) — geen plugin nodig;
  /// - **Native (Android/iOS)**: `app_links` (initial + lopende intenten).
  /// In beide gevallen wordt de token uit `…/invite/{token}` gehaald
  /// en aan [open] doorgegeven.
  static void initDeepLinks(InviteLink link) {
    if (kIsWeb) {
      final token = tokenFromUri(Uri.base);
      if (token != null) link.open(token);
    } else {
      _listenNativeLinks(link);
    }
  }

  static void _listenNativeLinks(InviteLink link) {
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

  /// De uitnodigingstoken uit een URI (`…/invite/{token}`),
  /// host-agnostisch.
  static String? tokenFromUri(Uri? uri) {
    if (uri == null) return null;
    final fromPath = _tokenFromPath(uri.path);
    if (fromPath != null) return fromPath;
    // Fallback: token als query-param (`…?token=…`).
    return uri.queryParameters['token'];
  }

  static String? _tokenFromPath(String? path) {
    if (path == null) return null;
    final match = RegExp(r'(^|/)invite/([^/?#]+)').firstMatch(path);
    return match?.group(2);
  }
}
