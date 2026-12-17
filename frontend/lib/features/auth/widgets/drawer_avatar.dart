import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_avatar.dart';
import 'package:frontend/core/widgets/app_shell.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/files/services/file_service.dart';

/// Groet op basis van het uur (Nederlandse conventie):
/// 04:00–11:59 → Goedemorgen, 12:00–17:59 → Goedemiddag,
/// 18:00–22:59 → Goedenavond, 23:00–03:59 → Goedenacht.
String greetingFor(DateTime time) {
  final hour = time.hour;
  if (hour >= 4 && hour < 12) return 'Goedemorgen';
  if (hour >= 12 && hour < 18) return 'Goedemiddag';
  if (hour >= 18 && hour < 23) return 'Goedenavond';
  return 'Goedenacht';
}

/// Avatar-slot voor de hamburgermenu ([AppShell.drawerAvatar]): de foto of
/// initialen van de ingelogde user, met daaronder de groet + voornaam
/// (bv. "Goedenavond, Tony") en, als de sessie een huishouden heeft
/// ([SessionState.currentHousehold] ≠ null — dus géén setup-fase met
/// 0 of 2+ huishoudens), de huishoudensnaam, gecentreerd boven de
/// eerste scheidingslijn.
///
/// `null` als er géén sessie is (anonieme schermen: login, reset, …) —
/// dan toont [AppShell] geen avatar en geen scheidingslijn.
///
/// Eén helper zodat alle roepers (dashboard, instellingen, profiel, …)
/// exact dezelfde groet-rij krijgen zonder elk zelf [AppAvatar] +
/// [FileService] te moeten draaden.
Widget? drawerAvatarFor(AuthService auth) {
  final user = auth.session.result?.user;
  if (user == null) return null;
  final files = FileService(auth.api);
  final firstName = user.displayName.trim().split(RegExp(r'\s+')).first;
  final household = auth.session.currentHousehold;
  return Center(
    child: Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppAvatar(
            initials: user.initials,
            size: 72,
            avatarRef: user.avatarRef,
            avatarLoader: files.avatarBytes,
          ),
          const SizedBox(height: 8),
          // Stijl-erfenis (kleur/grootte) komt van het drawer-thema zodra
          // de widget in de tree hangt; hier alleen de gewichting vastzetten.
          Text(
            '${greetingFor(DateTime.now())}, $firstName',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
          // Huishoudensnaam onder de groet (alleen met een
          // huishoudens-sessie; setup-fase toont géén naam).
          if (household != null) ...[
            const SizedBox(height: 4),
            Text(
              household.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13),
            ),
          ],
        ],
      ),
    ),
  );
}
