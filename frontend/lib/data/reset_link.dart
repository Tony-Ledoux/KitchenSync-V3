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
}
