import 'dart:async';

import 'package:flutter/material.dart';

import 'data/api_client.dart';
import 'data/api_config.dart';
import 'data/app_theme.dart';
import 'pages/login_page.dart';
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

  // Sessie herstellen bij opstart: als er tokens opgeslagen zijn (vorige
  // sessie), dan wordt die hersteld i.p.v. opnieuw inloggen. Fire-and-forget —
  // zodra de call binnen is meldt SessionState en MyApp toont het juiste
  // scherm (login → setup → app).
  unawaited(auth.restoreSession());

  runApp(MyApp(auth: auth));
}

/// Flow (API.md §2.1 v0.1.3):
/// [LoginPage] --login-->
///   - exact 1 huishouden → huishoudensgebonden sessie → [Home](SettingsPage tot nog toe)
///   - 0 of 2+ huishoudens → setup-sessie → [SetupPage]
///       (aanmaken / uitnodiging accepteren / kiezen) → gebonden sessie
/// [SettingsPage] --uitloggen--> [LoginPage].
/// De [SettingsPage] is ook vóór aanmelden bereikbaar (⚙️ op het loginscherm)
/// om o.a. de server-URL in te stellen.
class MyApp extends StatelessWidget {
  const MyApp({super.key, required this.auth});

  final AuthService auth;

  @override
  Widget build(BuildContext context) {
    // Bouwt het hele app-thema opnieuw zodra de instellingentoggle
    // [AppTheme.mode] verandert (donker ⇄ licht).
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
        home: _RootPage(auth: auth),
      ),
    );
  }
}

/// Bepaalt het startscherm op basis van de live [SessionState]:
/// - geen sessie → login;
/// - sessie zonder actief huishouden (setup) → setup-scherm;
/// - sessie met actief huishouden → het app-scherm.
///
/// [ListenableBuilder] zorgt dat de routing herbouwt zodra de sessie
/// verandert (login → setup → gebonden; logout → login).
class _RootPage extends StatelessWidget {
  const _RootPage({required this.auth});

  final AuthService auth;

  @override
  Widget build(BuildContext context) {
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
  }
}
