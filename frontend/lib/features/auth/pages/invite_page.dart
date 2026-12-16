import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_button.dart';
import 'package:frontend/core/widgets/app_shell.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/error_box.dart';
import 'package:frontend/features/settings/pages/settings_page.dart';

import '../services/auth_service.dart';

import 'login_page.dart';

/// Uitnodigingsacceptatie via deep link (API.md §3, v0.1.17).
///
/// De uitnodigingslink uit de e-mail opent de app met de link-token.
/// De acceptatie is **geauthenticeerd**: de aanroeper (via de
/// gateway-header `X-User-Id`) wordt als MEMBER aan het uitgenodigde
/// huishouden toegevoegd — de server maakt **nooit** een account aan.
///
/// - **Niet ingelogd** → dit scherm *halt*: eerst inloggen of
///   registreren, daarna terugkomen en de acceptatie volgen (de token
///   blijft in de link-toestand bewaard tot succes of annuleren).
/// - **Ingelogd** → één druk op "Uitnodiging accepteren" doet
///   `POST /auth/invitations/accept` met `{token}`; de sessie wordt
///   aangevuld (het uitgenodigde huishouden is actief) en [onDone]
///   wordt aangeroepen (de link staat af).
class InvitePage extends StatefulWidget {
  const InvitePage({
    super.key,
    required this.auth,
    required this.token,
    required this.onDone,
  });

  final AuthService auth;

  /// De uitnodigingstoken (deep link/QR) — intern vastgehouden, wordt
  /// op het scherm níet getoond (zelfde aanpak als de reset-token).
  final String token;

  /// Wordt aangeroepen na succes óf annuleren (→ link af, normale routing).
  final VoidCallback onDone;

  @override
  State<InvitePage> createState() => _InvitePageState();
}

class _InvitePageState extends State<InvitePage> {
  bool _accepting = false;
  String? _error;

  void _openLogin() {
    // Niet ingelogd → halt: inloggen/registreren. De token blijft in de
    // InviteLink-toestand bewaard. Na een succesvolle login keert dit
    // scherm automatisch terug (de [SessionState] meldt de wissel en
    // herbouwt hierbij de acceptatie-UI); annuleer je, dan kom je
    // gewoon terug op dit scherm.
    final navigator = Navigator.of(context);
    final session = widget.auth.session;
    void onSessionChange() {
      session.removeListener(onSessionChange);
      if (session.isLoggedIn) {
        navigator.pop();
      }
    }

    session.addListener(onSessionChange);
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => LoginPage(auth: widget.auth)),
    );
  }

  Future<void> _accept() async {
    setState(() {
      _error = null;
      _accepting = true;
    });
    try {
      final result = await widget.auth.acceptInvitation(token: widget.token);
      if (!mounted) return;
      setState(() => _accepting = false);
      final household = result.currentHousehold;
      AppSnackbar.showSuccess(
        context,
        household == null
            ? 'Uitnodiging geaccepteerd.'
            : 'Uitnodiging geaccepteerd — je bent nu lid van "${household.name}".',
      );
      widget.onDone();
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _accepting = false;
        });
      }
    } on NetworkException {
      if (mounted) {
        setState(() {
          _error =
              'Gateway niet bereikbaar — check de server-URL in de instellingen (⚙).';
          _accepting = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Iets ging mis. Probeer het opnieuw.';
          _accepting = false;
        });
      }
    }
  }

  void _cancel() {
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Live inlogstatus: na "inloggen" herbouwt dit scherm en toont de
    // acceptatie-UI (de token is ondertussen gewoon blijven staan).
    return ListenableBuilder(
      listenable: widget.auth.session,
      builder: (context, _) {
        if (!widget.auth.session.isLoggedIn) {
          return _haltNotLoggedIn();
        }
        return _acceptLoggedUser(theme);
      },
    );
  }

  /// Instellingen (o.a. de server-URL) zijn ook vóór aanmelden
  /// bereikbaar — zelfde gedrag als op het loginscherm.
  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(auth: widget.auth),
      ),
    );
  }

  /// Niet ingelogd: eerst inloggen/registreren, daarna terugkomen en de
  /// acceptatie volgen (de server maakt géén account aan tijdens accept).
  Widget _haltNotLoggedIn() {
    final theme = Theme.of(context);
    return AppShell(
      pageTitle: 'Uitnodiging accepteren',
      // Anoniem/overgangsscherm: het menu bevat alleen "Instellingen".
      onSettings: _openSettings,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.mark_email_read,
                      size: 48, color: theme.colorScheme.primary),
                  const SizedBox(height: 16),
                  Text(
                    'Log in om de uitnodiging te accepteren',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Je bent uitgenodigd voor een huishouden. Log in (of '
                    'maak een account aan) en kom hier terug — dan accepteer '
                    'je de uitnodiging direct voor je account.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 32),
                  AppButton(
                    label: 'Inloggen',
                    icon: Icons.login,
                    onPressed: _openLogin,
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: _cancel,
                    child: const Text('Nu niet'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Ingelogd: de uitnodiging direct accepteren (bearer-token).
  Widget _acceptLoggedUser(ThemeData theme) {
    return AppShell(
      pageTitle: 'Uitnodiging accepteren',
      // Anoniem/overgangsscherm: het menu bevat alleen "Instellingen".
      onSettings: _openSettings,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.home_work_outlined,
                      size: 48, color: theme.colorScheme.primary),
                  const SizedBox(height: 16),
                  Text(
                    'Je bent uitgenodigd',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Wil je lid worden van het huishouden dat je heeft '
                    'uitgenodigd? Je wordt er als lid toegevoegd.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 32),
                  if (_error != null) ...[
                    ErrorBox(message: _error!),
                    const SizedBox(height: 24),
                  ],
                  AppButton(
                    label: 'Uitnodiging accepteren',
                    icon: Icons.check_circle_outline,
                    loading: _accepting,
                    onPressed: _accepting ? null : _accept,
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: _accepting ? null : _cancel,
                    child: const Text('Nu niet'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
