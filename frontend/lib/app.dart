import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'package:frontend/core/data/app_theme.dart';
import 'package:frontend/features/auth/data/email_change_link.dart';
import 'package:frontend/features/auth/data/reset_link.dart';
import 'package:frontend/features/auth/pages/email_change_page.dart';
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
///
/// **E-mailwijziging (v0.1.13):** [EmailChangeLink.token] aanwezig →
/// [EmailChangePage] (analoog), na bevestiging/annuleren terug naar de normale
/// routing.
class MyApp extends StatelessWidget {
  /// [resetLink] en [emailChangeLink] zijn optioneel: zonder deep link
  /// (bv. tests) zijn de bijbehorende flows gewoon niet actief.
  MyApp({
    super.key,
    required this.auth,
    ResetLink? resetLink,
    EmailChangeLink? emailChangeLink,
  })  : resetLink = resetLink ?? ResetLink(),
        emailChangeLink = emailChangeLink ?? EmailChangeLink();

  final AuthService auth;
  final ResetLink resetLink;
  final EmailChangeLink emailChangeLink;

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
        // MaterialLocalizations: native datepickers (geboortedatum profiel)
        // met Nederlandse maand-/knopnamen.
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('nl')],
        home: _RootPage(
          auth: auth,
          resetLink: resetLink,
          emailChangeLink: emailChangeLink,
        ),
      ),
    );
  }
}

/// Bepaalt het startscherm op basis van de live [SessionState]:
/// - reset-link actief → [ResetPasswordPage] (vóór alles, v0.1.4);
/// - e-mailverificatielink actief → [EmailChangePage] (vóór alles, v0.1.13);
/// - geen sessie → login;
/// - sessie zonder actief huishouden (setup) → setup-scherm;
/// - sessie met actief huishouden → het app-scherm.
///
/// [ListenableBuilder] herbouwt zodra de sessie, de reset-link óf de
/// e-mailverificatielink verandert.
class _RootPage extends StatelessWidget {
  const _RootPage({
    required this.auth,
    required this.resetLink,
    required this.emailChangeLink,
  });

  final AuthService auth;
  final ResetLink resetLink;
  final EmailChangeLink emailChangeLink;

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
        // E-mailverificatielink (v0.1.13), analoog, vóór de sessie-routing.
        return ListenableBuilder(
          listenable: emailChangeLink,
          builder: (context, _) {
            final emailToken = emailChangeLink.token;
            if (emailToken != null) {
              return EmailChangePage(
                auth: auth,
                initialToken: emailToken,
                onDone: () => emailChangeLink.clear(),
              );
            }
            // Normale routing op basis van de sessie.
            return _sessionRoute();
          },
        );
      },
    );
  }

  Widget _sessionRoute() => ListenableBuilder(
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
