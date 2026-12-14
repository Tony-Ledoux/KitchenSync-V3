import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'package:frontend/core/data/app_theme.dart';
import 'package:frontend/features/auth/data/email_change_link.dart';
import 'package:frontend/features/auth/data/invite_link.dart';
import 'package:frontend/features/auth/data/reset_link.dart';
import 'package:frontend/features/auth/pages/email_change_page.dart';
import 'package:frontend/features/auth/pages/invite_page.dart';
import 'package:frontend/features/auth/pages/login_page.dart';
import 'package:frontend/features/auth/pages/reset_password_page.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/home/pages/home_page.dart';
import 'package:frontend/features/settings/pages/settings_page.dart';

/// Flow (API.md §2.1 v0.1.17):
/// [LoginPage] --login--> [HomePage] (dashboard, altijd na inloggen):
///   - actief huishouden → welkomstscherm met de huishoudenskaart;
///   - 0 huishoudens → melding "aanmaken in de instellingen";
///   - 2+ huishoudens, nog geen actief → eenmalige keuze (daarna verdwijnt
///     de lijst — wisselen zit in de instellingen).
/// De **balk onderaan** het dashboard gaat naar [SettingsPage] (ook vóór
/// aanmelden bereikbaar via ⚙️ op het loginscherm, voor o.a. de server-URL).
/// [SettingsPage] --uitloggen--> [LoginPage].
///
/// **Wachtwoord-reset (v0.1.4):** [ResetLink.token] aanwezig → [ResetPasswordPage],
/// ongeacht inlogstatus; na succes/annuleren valt de app terug op de normale routing.
///
/// **E-mailwijziging (v0.1.13):** [EmailChangeLink.token] aanwezig →
/// [EmailChangePage] (analoog), na bevestiging/annuleren terug naar de normale
/// routing.
///
/// **Uitnodiging (v0.1.17):** [InviteLink.token] aanwezig → [InvitePage]
/// (halt als niet ingelogd; de acceptatie is geauthenticeerd en de server
/// maakt géén account aan), na succes/annuleren terug naar de normale routing.
class MyApp extends StatelessWidget {
  /// [resetLink] en [emailChangeLink] zijn optioneel: zonder deep link
  /// (bv. tests) zijn de bijbehorende flows gewoon niet actief.
  MyApp({
    super.key,
    required this.auth,
    ResetLink? resetLink,
    EmailChangeLink? emailChangeLink,
    InviteLink? inviteLink,
  })  : resetLink = resetLink ?? ResetLink(),
        emailChangeLink = emailChangeLink ?? EmailChangeLink(),
        inviteLink = inviteLink ?? InviteLink();

  final AuthService auth;
  final ResetLink resetLink;
  final EmailChangeLink emailChangeLink;
  final InviteLink inviteLink;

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
          inviteLink: inviteLink,
        ),
      ),
    );
  }
}

/// Bepaalt het startscherm op basis van de live [SessionState]:
/// - reset-link actief → [ResetPasswordPage] (vóór alles, v0.1.4);
/// - e-mailverificatielink actief → [EmailChangePage] (vóór alles, v0.1.13);
/// - uitnodigingslink actief → [InvitePage] (vóór alles, v0.1.17);
/// - geen sessie → login;
/// - sessie → [HomePage] dashboard (actief huishouden / 0 / kiezen;
///   instellingen via de balk onderaan).
///
/// [ListenableBuilder] herbouwt zodra de sessie of één van de links
/// verandert. Bij **uitloggen** (sessie → leeg) wordt de route-stack
/// teruggepopt naar de root, zodat een openstaand instellingen-scherm
/// niet boven het loginscherm blijft hangen.
class _RootPage extends StatefulWidget {
  const _RootPage({
    required this.auth,
    required this.resetLink,
    required this.emailChangeLink,
    required this.inviteLink,
  });

  final AuthService auth;
  final ResetLink resetLink;
  final EmailChangeLink emailChangeLink;
  final InviteLink inviteLink;

  @override
  State<_RootPage> createState() => _RootPageState();
}

class _RootPageState extends State<_RootPage> {
  /// Uitloggen (of: sessie verdwenen) → terug naar de eerste route
  /// (het loginscherm). No-op als de stack al op de root staat.
  void _onSession() {
    if (!widget.auth.session.isLoggedIn) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
      });
    }
  }

  @override
  void initState() {
    super.initState();
    widget.auth.session.addListener(_onSession);
  }

  @override
  void dispose() {
    widget.auth.session.removeListener(_onSession);
    super.dispose();
  }

  AuthService get auth => widget.auth;
  ResetLink get resetLink => widget.resetLink;
  EmailChangeLink get emailChangeLink => widget.emailChangeLink;
  InviteLink get inviteLink => widget.inviteLink;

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
            // Uitnodigingslink (v0.1.17), analoog, vóór de sessie-routing.
            return ListenableBuilder(
              listenable: inviteLink,
              builder: (context, _) {
                final inviteToken = inviteLink.token;
                if (inviteToken != null) {
                  return InvitePage(
                    auth: auth,
                    token: inviteToken,
                    onDone: () => inviteLink.clear(),
                  );
                }
                // Normale routing op basis van de sessie.
                return _sessionRoute();
              },
            );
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
          // Ingelogd (v0.1.17, vervangt het oude setup-scherm): dashboard
          // met de huishoudestaat (actief / 0 / kiezen) en de instellingen
          // via de balk onderaan.
          return HomePage(auth: auth);
        },
      );
}
