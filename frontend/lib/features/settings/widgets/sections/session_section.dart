import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_confirm_dialog.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/settings/widgets/settings_section.dart';

/// "Sessie"-sectie (alleen ingelogd): uitloggen — bevestigingsdialoog,
/// daarna `POST /auth/logout` (refresh-sessie intrekken) en de lokale
/// tokens wissen. De navigatie terug naar het loginscherm doet [MyApp]
/// via de [SessionState].
class SessionSection extends StatefulWidget {
  const SessionSection({super.key, required this.auth});

  final AuthService auth;

  @override
  State<SessionSection> createState() => _SessionSectionState();
}

class _SessionSectionState extends State<SessionSection> {
  bool _loggingOut = false;

  /// Bevestigingsdialoog vóór `POST /auth/logout` (destructief: de
  /// refresh-sessie wordt ingetrokken) — één herbruikbare [AppConfirmDialog]
  /// in plaats van een inline AlertDialog.
  Future<void> _confirmLogout() async {
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Uitloggen?',
      message:
          'Je refresh-sessie wordt voor dit huishouden ingetrokken. '
          'Je kunt gerust weer inloggen.',
      confirmLabel: 'Uitloggen',
      danger: true,
    );
    if (confirmed) _logout();
  }

  Future<void> _logout() async {
    setState(() => _loggingOut = true);
    try {
      await widget.auth.logout();
      // Sessie is gewist — MyApp navigeert via SessionState terug naar login;
      // de snackbar is app-breed (ScaffoldMessenger) en blijft dus zichtbaar.
      if (!mounted) return;
      AppSnackbar.showSuccess(context, 'Succesvol afgemeld.');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _loggingOut = false);
      AppSnackbar.showError(context, 'Uitloggen mislukte: ${e.message}');
    } catch (_) {
      if (!mounted) return;
      setState(() => _loggingOut = false);
      AppSnackbar.showError(context, 'Uitloggen mislukte. Probeer het opnieuw.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSection(
      title: 'Sessie',
      children: [
        SettingsTile(
          icon: Icons.logout,
          label: 'Uitloggen',
          subtitle: _loggingOut
              ? 'Sessie wordt beëindigd…'
              : 'Intrekt de refresh-sessie en verwijdert de tokens',
          danger: true,
          trailing: _loggingOut
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
          onTap: _loggingOut ? null : _confirmLogout,
        ),
      ],
    );
  }
}
