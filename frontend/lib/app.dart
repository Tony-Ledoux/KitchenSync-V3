import 'package:flutter/material.dart';

import 'package:frontend/core/data/app_theme.dart';
import 'package:frontend/features/auth/data/reset_link.dart';
import 'package:frontend/features/auth/pages/login_page.dart';
import 'package:frontend/features/auth/pages/reset_password_page.dart';
import 'package:frontend/features/auth/pages/setup_page.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/settings/pages/settings_page.dart';

/// Flow (API.md §2.1 v0.1.3):
/// [LoginPage] --login-->
///   - exact 1 huishouden → huishoudensgebonden sessie → [SettingsPage] (het app-scherm)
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
