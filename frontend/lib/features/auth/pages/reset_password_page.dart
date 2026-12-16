import 'dart:async';

import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_button.dart';
import 'package:frontend/core/widgets/app_password_field.dart';
import 'package:frontend/core/widgets/app_shell.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/error_box.dart';
import 'package:frontend/features/settings/pages/settings_page.dart';

import '../services/auth_service.dart';

/// Wachtwoord-reset-scherm (API.md §3, v0.1.8).
///
/// De machtiging ([initialToken]) is reeds verkregen en wordt **niet**
/// getoond — de gebruiker is hier via één van twee paden belandd:
///
/// - **Deep link / QR**: de link uit de e-mail opent de app met de
///   link-token; het scherm verifieert die eerst (read-only statuscheck)
///   en toont daarna direct "nieuw wachtwoord invoeren".
/// - **Code + e-mailadres** (v0.1.8): de "Wachtwoord vergeten"-dialoog
///   heeft code én e-mailadres gecontroleerd (`POST /verify-code`) en de
///   server heeft een token gemint — die wordt hier als [initialToken]
///   doorgestuurd (zelfde machtigingsvorm als de deep link).
///
/// Een al-gebruikte of verlopen token toont de fout **vóór** invoer van
/// het wachtwoord. Na succes roept het scherm [onDone] aan (app gaat
/// terug naar login; de user logt in met het nieuwe wachtwoord).
class ResetPasswordPage extends StatefulWidget {
  const ResetPasswordPage({
    super.key,
    required this.auth,
    required this.initialToken,
    this.showBackButton = false,
    required this.onDone,
  });

  final AuthService auth;

  /// De reset-token (deep link/QR, of de gemitte token na de
  /// code-check) — intern vastgehouden, wordt op het scherm níet getoond.
  final String initialToken;

  /// Toont een appbar met terugknop. `true` als het scherm vanuit de
  /// "Wachtwoord vergeten"-dialoog is gepusht (daaronder zit de
  /// login-route); de deep-link-variant is het startscherm en heeft
  /// daarin geen zin.
  final bool showBackButton;

  /// Wordt aangeroepen na succes (→ loginscherm) of annuleren.
  final VoidCallback onDone;

  @override
  State<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends State<ResetPasswordPage> {
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _submitting = false;

  String? _passwordError;
  String? _confirmError;
  String? _formError;

  /// Token-status (API.md v0.1.5): `204` = geldig. Ongeldig (404/410/409)
  /// → wachtwoordvelden + submit-knop zijn verborgen: géén gegevens
  /// invoeren vóórdat de link geldig is.
  bool _checkingToken = false;
  bool _tokenInvalid = false;
  String? _statusError;

  @override
  void initState() {
    super.initState();
    // De token direct verifiëren (API.md v0.1.5) — een al-gebruikte of
    // verlopen token moet de fout tonen vóór invoer van het wachtwoord.
    unawaited(_checkTokenStatus());
  }

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  String? _validatePassword(String? value) {
    final pw = value ?? '';
    if (pw.isEmpty) return 'Wachtwoord is verplicht.';
    if (pw.length < 8) return 'Wachtwoord moet minstens 8 tekens zijn.';
    return null;
  }

  String? _validateConfirm(String? value) {
    final confirm = value ?? '';
    if (confirm.isEmpty) return 'Herhaal het wachtwoord.';
    if (confirm != _passwordController.text) {
      return 'Wachtwoorden komen niet overeen.';
    }
    return null;
  }

  /// Read-only statuscheck (API.md v0.1.5): `204` = geldige token.
  /// `404`/`410`/`409` komen binnen als [ApiException] met de Nederlandse
  /// melding (zelfde als bij confirm) → [_tokenInvalid] zet de
  /// wachtwoordvelden af. Een netwerkfout blokkeert niet hard (gebruiker
  /// kan alsnog proberen — confirm faalt dan op dezelfde manier).
  Future<void> _checkTokenStatus() async {
    setState(() {
      _checkingToken = true;
      _statusError = null;
    });
    try {
      await widget.auth.checkPasswordResetStatus(widget.initialToken);
      if (!mounted) return;
      setState(() {
        _checkingToken = false;
        _tokenInvalid = false;
        _statusError = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _checkingToken = false;
        _tokenInvalid = true;
        _statusError = e.message;
      });
    } on NetworkException {
      if (!mounted) return;
      setState(() {
        _checkingToken = false;
        _statusError =
            'Gateway niet bereikbaar — check de server-URL in de instellingen (⚙).';
      });
    }
  }

  Future<void> _submit() async {
    // Defensief: een ongeldige token levert géén credentials in (de
    // submit-knop is in de UI al verborgen).
    if (_tokenInvalid) return;
    final password = _passwordController.text;
    final errors = <String?>[
      _validatePassword(password),
      _validateConfirm(_confirmController.text),
    ];
    if (errors.any((e) => e != null)) {
      setState(() {
        _passwordError = _validatePassword(password);
        _confirmError = _validateConfirm(_confirmController.text);
        _formError = null;
      });
      return;
    }

    setState(() {
      _formError = null;
      _submitting = true;
    });

    try {
      await widget.auth
          .confirmPasswordReset(widget.initialToken, password);
      if (!mounted) return;
      // Laadstatus opheffen vóór onDone (knop mag niet vastspinnen).
      setState(() => _submitting = false);
      AppSnackbar.showSuccess(
        context,
        'Wachtwoord gewijzigd — log in met je nieuwe wachtwoord.',
      );
      widget.onDone();
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _formError = e.message;
          _submitting = false;
        });
      }
    } on NetworkException {
      if (mounted) {
        setState(() {
          _formError =
              'Gateway niet bereikbaar — check de server-URL in de instellingen (⚙).';
          _submitting = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _formError = 'Iets ging mis. Probeer het opnieuw.';
          _submitting = false;
        });
      }
    }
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AppShell(
      pageTitle: 'Wachtwoord resetten',
      // Anoniem scherm: het menu bevat alleen "Instellingen".
      onSettings: _openSettings,
      // Terug-pijl alleen als het scherm gepusht is (deep-link-variant
      // is het startscherm en heeft daarin geen zin).
      automaticallyImplyLeading: widget.showBackButton,
      onBack: () {
        if (!_submitting) widget.onDone();
      },
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Kies een nieuw wachtwoord',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Je huidige wachtwoord wordt vervangen. Na het resetten '
                    'log je in met je nieuwe wachtwoord.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 32),

                  if (_statusError != null) ...[
                    // Ongeldige token (v0.1.5: al gebruikt/verlopen/onbekend,
                    // óf gateway niet bereikbaar): géén wachtwoordvelden en
                    // géén reset-knop — de fout is vóór invoer van
                    // credentials. Vraag een nieuwe link via
                    // "Wachtwoord vergeten" op het loginscherm.
                    ErrorBox(message: _statusError!),
                    const SizedBox(height: 16),
                    AppButton(
                      label: 'Terug naar inloggen',
                      icon: Icons.login,
                      onPressed: widget.onDone,
                    ),
                  ] else ...[
                    AppPasswordField(
                      controller: _passwordController,
                      label: 'Nieuw wachtwoord',
                      textInputAction: TextInputAction.next,
                      autofillHints: const ['new-password'],
                      error: _passwordError,
                      onSubmitted: (_) =>
                          setState(() => _passwordError = _validatePassword(_passwordController.text)),
                    ),
                    const SizedBox(height: 16),
                    AppPasswordField(
                      controller: _confirmController,
                      label: 'Herhaal nieuw wachtwoord',
                      icon: Icons.lock_reset,
                      textInputAction: TextInputAction.done,
                      autofillHints: const ['new-password'],
                      error: _confirmError,
                      onSubmitted: (_) =>
                          setState(() => _confirmError = _validateConfirm(_confirmController.text)),
                    ),

                    if (_formError != null) ...[
                      const SizedBox(height: 16),
                      ErrorBox(message: _formError!),
                    ],
                    const SizedBox(height: 24),

                    // Ook uitgeschakeld tijdens de statuscheck, zodat er
                    // niet tegelijk wordt ingediend en gecheckt.
                    AppButton(
                      label: 'Wachtwoord resetten',
                      icon: Icons.save,
                      loading: _submitting || _checkingToken,
                      onPressed: _submitting || _checkingToken ? null : _submit,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
