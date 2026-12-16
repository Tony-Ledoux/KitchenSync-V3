import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_shell.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/auth/services/logout_feedback.dart';
import 'package:frontend/features/home/widgets/home_scaffold.dart';

/// De menu-inhoud die de instellingsschermen en hun subpagina's delen:
///
/// - de **zes dashboard-tabs** — van buiten het dashboard terug naar de
///   root (`popUntil`);
/// - **Uitloggen** — de gedeelde [logoutWithFeedback] (zelfde als het
///   dashboard en de "Sessie"-sectie).
///
/// "Instellingen" hoort níét hier: het is per pagina anders (op het
/// instellingenscherm zelf → root; op een subpagina → één `pop`).
class SettingsNav {
  SettingsNav._();

  static List<AppMenuItem> navItems(BuildContext context) => [
        for (final (icon, label) in HomeScaffold.destinations)
          AppMenuItem(
            icon: icon,
            label: label,
            onTap: () =>
                Navigator.of(context).popUntil((route) => route.isFirst),
          ),
      ];

  /// "Uitloggen" met de gedeelde call + snackbar.
  static Future<void> logout(BuildContext context, AuthService auth) =>
      logoutWithFeedback(context, auth);
}
