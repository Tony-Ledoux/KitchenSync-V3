import 'dart:async';

import 'package:flutter/material.dart';

import 'app.dart';
import 'core/data/api_client.dart';
import 'core/data/api_config.dart';
import 'core/data/app_theme.dart';
import 'core/data/cache_config.dart';
import 'core/data/onboarding_prefs.dart';
import 'features/auth/data/email_change_link.dart';
import 'features/auth/data/invite_link.dart';
import 'features/auth/data/reset_link.dart';
import 'features/auth/services/auth_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Ladt de door de gebruiker ingestelde server-URL (default: localhost:8080),
  // de thememodus (default: systeem), de data-cache-TTL (default: 3 min) en
  // de onboarding-state (per-gebruiker voltooi-lijst + per-huishouden
  // banner-dismissal, v0.1.36).
  await ApiConfig.load();
  await AppTheme.load();
  await CacheConfig.load();
  await OnboardingPrefs.load();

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
  ResetLink.initDeepLinks(resetLink);

  // E-mailverificatie deep link (API.md §3, v0.1.13): verificatielink uit
  // de e-mail → direct het bevestigingsscherm (zelfde aanpak).
  final emailChangeLink = EmailChangeLink();
  EmailChangeLink.initDeepLinks(emailChangeLink);

  // Uitnodigings deep link (API.md §3, v0.1.17): uitnodigingslink uit de
  // e-mail → het uitnodigingsscherm (halt als niet ingelogd; de acceptatie
  // is geauthenticeerd — dezelfde aanpak als de links hierboven).
  final inviteLink = InviteLink();
  InviteLink.initDeepLinks(inviteLink);

  runApp(
    MyApp(
      auth: auth,
      resetLink: resetLink,
      emailChangeLink: emailChangeLink,
      inviteLink: inviteLink,
    ),
  );
}
