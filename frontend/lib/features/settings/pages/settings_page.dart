import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_shell.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/auth/widgets/drawer_avatar.dart';
import 'package:frontend/features/files/services/file_service.dart';

import '../widgets/sections/account_section.dart';
import '../widgets/sections/connection_section.dart';
import '../widgets/sections/general_section.dart';
import '../widgets/sections/households_section.dart';
import '../widgets/sections/profile_header.dart';
import '../widgets/sections/session_section.dart';
import 'settings_nav.dart';

/// Instellingen-scherm — bereikbaar **vóór én na** aanmelden.
///
/// Deze pagina is een **orchestrator**: ze toont de sessietoestand en
/// componeert de secties — elke sectie is een zelfstandige widget met
/// haar eigen logica (dialogen, API-calls, lading-states):
///
/// - [ProfileHeader] (alleen ingelogd): avatar + naam + e-mail.
/// - [ConnectionSection] (altijd): backend-URL instellen en testen.
/// - [AccountSection] (ingelogd): profiel + wachtwoord.
/// - [HouseholdsSection] (ingelogd): de huishoudensboom + nieuw + uitnodiging.
/// - [GeneralSection] (altijd): donkere modus + over de app.
/// - [SessionSection] (ingelogd): uitloggen.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.auth});

  /// Live sessietoestand (user + huishoudens + actief huishouden).
  final AuthService auth;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  /// Avatar-opslag (API.md §7): alleen [ProfileHeader] heeft het nodig
  /// (afbeelding tonen); de rest van de pagina is er blind voor.
  late final FileService _files = FileService(widget.auth.api);

  /// Al het sessiedata komt uit de [AuthService] (API.md §3) — dit scherm
  /// toont het, het bepaalt de navigatie niet (dat doet MyApp via SessionState).
  ///
  /// De [ListenableBuilder] herbouwt de pagina bij **elke** sessiewissel
  /// (login/uitloggen/wisselen/aanmaken/uitnodiging accepteren): deze pagina
  /// staat op een eigen route en zou anders stalle huishoudens tonen.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.auth.session,
        builder: (context, _) {
          final session = widget.auth.session;
          final user = session.result?.user;
          final loggedIn = user != null;

          return AppShell(
            pageTitle: loggedIn ? 'Instellingen' : 'Instellingen · Verbinding',
            menuItems: SettingsNav.navItems(context),
            // Op dit scherm zelf: terug naar de root (het dashboard).
            onSettings: () =>
                Navigator.of(context).popUntil((route) => route.isFirst),
            // Uitloggen onderaan het menu (alleen als er een sessie is;
            // vóór aanmelden is er géén sessie te intrekken).
            onLogout: loggedIn
                ? () => SettingsNav.logout(context, widget.auth)
                : null,
            // Avatar bovenaan het menu (alleen als er een sessie is).
            drawerAvatar: loggedIn ? drawerAvatarFor(widget.auth) : null,
            // Terug-pijl alleen als dit scherm gepusht is (van het
            // dashboard); bij 0 huishoudens is het de root.
            automaticallyImplyLeading: Navigator.of(context).canPop(),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                // ── Profiel (alleen ingelogd) ─────────────────────────
                if (user != null) ProfileHeader(user: user, files: _files),

                // ── Verbinding (altijd zichtbaar) ─────────────────────
                const ConnectionSection(),

                // ── Account + Huishoudens (alleen ingelogd) ──────────
                if (loggedIn) AccountSection(auth: widget.auth),
                if (loggedIn) HouseholdsSection(auth: widget.auth),

                // ── Algemeen (altijd zichtbaar, ook vóór aanmelden) ──
                const GeneralSection(),

                // ── Sessie (alleen ingelogd) ─────────────────────────
                if (loggedIn) SessionSection(auth: widget.auth),
              ],
            ),
          );
        },
      );
}
