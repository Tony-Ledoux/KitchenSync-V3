import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:app_links/app_links.dart';

import 'data/api_client.dart';
import 'data/api_config.dart';
import 'data/app_theme.dart';
import 'data/reset_link.dart';
import 'pages/login_page.dart';
import 'pages/reset_password_page.dart';
import 'pages/settings_page.dart';
import 'pages/setup_page.dart';
import 'services/auth_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Ladt de door de gebruiker ingestelde server-URL (default: localhost:8080)
  // en de thememodus (default: systeem).
  await ApiConfig.load();
  await AppTheme.load();

  // Eén centrale API-laag (AGENTS.md: "API-calls alleen via serviceklassen")
  // + de auth-service die erop draait (docs/API.md §3).
  final api = ApiClient();
  final auth = AuthService(api);

  // Sessie verdwenen (401 met SESSION_EXPIRED/SESSION_COMPROMISED/…):
  // tokens zijn gewist → app toont weer het loginscherm.
  api.onSessionLost = (_) => auth.session.clear();

  // Sessie herstellen bij appstart: als er tokens opgeslagen zijn (vorige
  // sessie), dan wordt die hersteld i.p.v. opnieuw inloggen. Fire-and-forget —
  // zodra de call binnen is meldt SessionState en MyApp toont het juiste
  // scherm (login → setup → app).
  unawaited(auth.restoreSession());

  // Wachtwoord-reset deep link (API.md §3, v0.1.4): link uit de e-mail →
  // direct het reset-scherm. Web leest de URL; Android ontvangt een intent.
  final resetLink = ResetLink();
  _initDeepLinks(resetLink);

  runApp(MyApp(auth: auth, resetLink: resetLink));
}

/// Registreert de deep-linkbronnen per platform (API.md v0.1.4):
/// - **Web**: leest `window.location.pathname` (geen plugin nodig);
/// - **Native (Android/iOS)**: `app_links` (initial + lopende intenten).
/// In beide gevallen wordt de token uit `…/reset-password/{token}` gehaald.
void _initDeepLinks(ResetLink resetLink) {
  if (kIsWeb) {
    // Uri.base = window.location.href op de web-runtime (dart:core):
    // de user kwam binnen via {base}/reset-password/{token}.
    final token = _tokenFromUri(Uri.base);
    if (token != null) resetLink.open(token);
  } else {
    _listenNativeLinks(resetLink);
  }
}

void _listenNativeLinks(ResetLink resetLink) {
  final appLinks = AppLinks();
  // Initial link (app opgestart vanuit de e-mailapp).
  appLinks.getInitialLink().then((uri) {
    final token = _tokenFromUri(uri);
    if (token != null) resetLink.open(token);
  });
  // Links tijdens de app-leven (user klikt op de link met de app al open).
  appLinks.uriLinkStream.listen((uri) {
    final token = _tokenFromUri(uri);
    if (token != null) resetLink.open(token);
  });
}

/// De reset-token uit een URI (`…/reset-password/{token}`), host-agnostisch.
String? _tokenFromUri(Uri? uri) {
  if (uri == null) return null;
  final fromPath = _tokenFromPath(uri.path);
  if (fromPath != null) return fromPath;
  // Fallback: token als query-param (`…?token=…`).
  return uri.queryParameters['token'];
}

String? _tokenFromPath(String? path) {
  if (path == null) return null;
  final match = RegExp(r'(^|/)reset-password/([^/?#]+)').firstMatch(path);
  return match?.group(2);
}

/// Flow (API.md §2.1 v0.1.3):
/// [LoginPage] --login-->
///   - exact 1 huishouden → huishoudensgebonden sessie → [Home](SettingsPage tot nog toe)
///   - 0 of 2+ huishoudens → setup-sessie → [SetupPage]
///       (aanmaken / uitnodiging accepteren / kiezen) → gebonden sessie
/// [SettingsPage] --uitloggen--> [LoginPage].
/// De [SettingsPage] is ook vóór aanmelden bereikbaar (⚙️ op het loginscherm)
/// om o.a. de server-URL in te stellen.
///
/// **Wachtwoord-reset (v0.1.4):** [ResetLink.token] aanwezig → [ResetPasswordPage],
/// ongeacht inlogstatus; na succes/annuleren valt de app terug op de normale routing.
class MyApp extends StatelessWidget {
  /// [resetLink] is optioneel: zonder deep link (bv. tests) is de
  /// wachtwoord-reset-flow gewoon niet actief.
  MyApp({super.key, required this.auth, ResetLink? resetLink})
      : resetLink = resetLink ?? ResetLink();

  final AuthService auth;
  final ResetLink resetLink;

  @override
  Widget build(BuildContext context) {
    // Bouwt het hele app-thema opnieuw zodra de instellingentoggle
    // [AppTheme.mode] verandert (donker ⇔ licht).
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppTheme.notifier,
      builder: (context, mode, _) => MaterialApp(
        title: 'KitchenSync',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo)),
        darkTheme: ThemeData(
          brightness: Brightness.dark,
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo, brightness: Brightness.dark),
        ),
        themeMode: mode,
        home: _RootPage(auth: auth, resetLink: resetLink),
      ),
    );
  }
}

/// Bepaalt het startscherm op basis van de live [SessionState]:
/// - reset-link actief → [ResetPasswordPage] (vóór alles, v0.1.4);
/// - geen sessie → login;
/// - sessie zonder actief huishouden (setup) → setup-scherm;
/// - sessie met actief huishouden → het app-scherm.
///
/// [ListenableBuilder] herbouwt zodra de sessie óf de reset-link verandert.
class _RootPage extends StatelessWidget {
  const _RootPage({required this.auth, required this.resetLink});

  final AuthService auth;
  final ResetLink resetLink;

  @override
  Widget build(BuildContext context) {
    // Reset-link (v0.1.4) staat vóór de inlog-routing.
    return ListenableBuilder(
      listenable: resetLink,
      builder: (context, _) {
        final resetToken = resetLink.token;
        if (resetToken != null) {
          return ResetPasswordPage(
            auth: auth,
            initialToken: resetToken,
            onDone: () => resetLink.clear(),
          );
        }
        // Normale routing op basis van de sessie.
        return ListenableBuilder(
          listenable: auth.session,
          builder: (context, _) {
            final session = auth.session;
            if (!session.isLoggedIn) {
              return LoginPage(auth: auth);
            }
            if (session.currentHousehold == null) {
              return SetupPage(auth: auth);
            }
            return SettingsPage(auth: auth);
          },
        );
      },
    );
  }
}
