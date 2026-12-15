import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_button.dart';
import 'package:frontend/core/widgets/app_logo.dart';
import 'package:frontend/core/widgets/app_password_field.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/core/widgets/error_box.dart';
import 'package:frontend/features/auth/pages/reset_password_page.dart';
import 'package:frontend/features/settings/pages/settings_page.dart';

import '../services/auth_service.dart';
import '../widgets/forgot_password_dialog.dart';

/// Login-scherm (API-koppeling: `docs/API.md` §3).
///
/// Drie modi: **inloggen** (e-mail + wachtwoord), **registreren**
/// (e-mail + wachtwoord + herhaal; registreert én logt direct in) en
/// **wachtwoord vergeten** (e-mail → reset-link; API.md §3 v0.1.4).
/// De reset-link zelf opent de app via deep link op het reset-scherm
/// ([ResetPasswordPage] — zie `main.dart`).
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.auth});

  /// De auth-service (API.md §3) — doet de echte calls.
  final AuthService auth;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

enum _LoginMode { login, register }

class _LoginPageState extends State<LoginPage> {
  _LoginMode _mode = _LoginMode.login;

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _submitting = false;

  String? _emailError;
  String? _passwordError;
  String? _confirmError;
  String? _formError;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _switchMode(_LoginMode mode) {
    setState(() {
      _mode = mode;
      _emailError = null;
      _passwordError = null;
      _confirmError = null;
      _formError = null;
    });
  }

  String? _validateEmail(String? value) {
    final email = (value ?? '').trim();
    if (email.isEmpty) return 'E-mail is verplicht.';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return 'Voer een geldig e-mailadres in.';
    }
    return null;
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

  Future<void> _submit() async {
    final errors = <String?>[
      _validateEmail(_emailController.text),
      _validatePassword(_passwordController.text),
      if (_mode == _LoginMode.register) _validateConfirm(_confirmController.text),
    ];
    if (errors.any((e) => e != null)) {
      setState(() {
        _emailError = errors[0];
        _passwordError = errors[1];
        _confirmError = _mode == _LoginMode.register ? errors[2] : null;
        _formError = null;
      });
      return;
    }

    final email = _emailController.text.trim();
    final password = _passwordController.text;
    setState(() {
      _formError = null;
      _submitting = true;
    });

    try {
      // Echte calls (API.md §3): registreer + inloggen in één flow.
      if (_mode == _LoginMode.register) {
        await widget.auth.register(email, password);
      } else {
        await widget.auth.login(email, password);
      }
      // Sessie is gezet — MyApp navigeert via SessionState
      // (setup-scherm als er geen/meeerdere huishoudens zijn).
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

  void _openSettings() {
    // Instellingen zijn vóór aanmelden bereikbaar (o.a. om de server-URL
    // in te stellen) — terug met Navigator.pop.
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(auth: widget.auth),
      ),
    );
  }

  /// Wachtwoord vergeten (API.md §3 v0.1.4 + v0.1.8): e-mail → `request`
  /// (altijd hetzelfde antwoord — anti-lek) → "check je inbox" + code-veld.
  /// De dialoog checkt code + e-mailadres (`verify-code`) en ontvangt de
  /// door de server gemitte token; die opent het reset-scherm. De
  /// reset-link in de e-mail opent de app via deep link op hetzelfde scherm.
  void _openForgotPassword() {
    final currentEmail = _emailController.text.trim();
    // Bottom sheet (niet AlertDialog): met het open toetsenbord blijft de
    // sheet binnen het zichtbare venster, een dialog zou vastschuiven.
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (dialogContext) {
        return ForgotPasswordDialog(
          auth: widget.auth,
          initialEmail: _validEmail(currentEmail) ? currentEmail : null,
          onDone: (token) {
            Navigator.of(dialogContext).pop();
            // De server gaf de gemitte token (code + e-mailadres gecheckt)
            // → het reset-scherm opent met die token; null = geannuleerd.
            if (token != null) {
              _openResetPageWithToken(token);
            }
          },
        );
      },
    );
  }

  /// Reset-scherm via de gemitte token (v0.1.8): de server heeft code +
  /// e-mailadres gecontroleerd en een token gemint; het scherm toont
  /// alleen de wachtwoordvelden en bevestigt met die token.
  void _openResetPageWithToken(String token) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ResetPasswordPage(
          auth: widget.auth,
          initialToken: token,
          showBackButton: true,
          onDone: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }

  bool _validEmail(String? email) {
    final value = (email ?? '').trim();
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isRegister = _mode == _LoginMode.register;

    return Scaffold(
      body: SafeArea(
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const AppLogo(),
                      const SizedBox(height: 8),
                      Text(
                        isRegister ? 'Maak een account' : 'Welkom terug',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        isRegister
                            ? 'Registreer om te koken, plannen en boodschappen te doen met je huishouden.'
                            : 'Log in om je huishouden op te roepen.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 32),

                      AppTextField(
                        controller: _emailController,
                        label: 'E-mail',
                        icon: Icons.email_outlined,
                        hint: 'jouw@voorbeeld.be',
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autofillHints: const ['email'],
                        error: _emailError,
                        onSubmitted: (_) =>
                            setState(() => _emailError = _validateEmail(_emailController.text)),
                      ),
                      const SizedBox(height: 16),

                      AppPasswordField(
                        controller: _passwordController,
                        label: 'Wachtwoord',
                        textInputAction: isRegister ? TextInputAction.next : TextInputAction.done,
                        autofillHints: isRegister ? ['new-password'] : ['password'],
                        error: _passwordError,
                        onSubmitted: (_) {
                          if (!isRegister) _submit();
                        },
                      ),
                      if (isRegister) ...[
                        const SizedBox(height: 16),
                        AppPasswordField(
                          controller: _confirmController,
                          label: 'Herhaal wachtwoord',
                          textInputAction: TextInputAction.done,
                          autofillHints: const ['new-password'],
                          error: _confirmError,
                          onSubmitted: (_) => _submit(),
                        ),
                      ],
                      if (_formError != null) ...[
                        const SizedBox(height: 16),
                        ErrorBox(message: _formError!),
                      ],
                      const SizedBox(height: 24),

                      AppButton(
                        label: isRegister ? 'Account aanmaken' : 'Inloggen',
                        icon: isRegister ? Icons.person_add_alt_1 : Icons.login,
                        loading: _submitting,
                        onPressed: _submitting ? null : _submit,
                      ),
                      const SizedBox(height: 16),

                      if (_mode == _LoginMode.login)
                        TextButton(
                            onPressed: _submitting ? null : _openForgotPassword,
                           child: const Text('Wachtwoord vergeten?'),
                        ),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              isRegister ? 'Al een account?' : 'Nog geen account?',
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                          TextButton(
                            onPressed: _submitting
                                ? null
                                : () => _switchMode(isRegister ? _LoginMode.login : _LoginMode.register),
                            child: Text(isRegister ? 'Inloggen' : 'Registreren'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // Instellingen (o.a. server-URL) vóór aanmelden.
            Padding(
              padding: const EdgeInsets.all(12),
              child: IconButton(
                tooltip: 'Instellingen',
                icon: const Icon(Icons.settings_outlined),
                onPressed: _openSettings,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
