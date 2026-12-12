import 'package:flutter/material.dart';

import 'settings_page.dart';
import '../data/api_exception.dart';
import '../services/auth_service.dart';
import '../widgets/app_button.dart';
import '../widgets/app_logo.dart';
import '../widgets/app_text_field.dart';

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

  bool _obscurePassword = true;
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

  /// Wachtwoord vergeten (API.md §3 v0.1.4): e-mail → `request` (altijd
  /// hetzelfde antwoord — anti-lek) → "check je inbox". De reset-link in de
  /// e-mail opent de app op het reset-scherm (deep link, zie `main.dart`).
  void _openForgotPassword() {
    final currentEmail = _emailController.text.trim();
    showDialog<void>(
      context: context,
      builder: (dialogContext) => _ForgotPasswordDialog(
        auth: widget.auth,
        initialEmail: _validEmail(currentEmail) ? currentEmail : null,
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

                      AppTextField(
                        controller: _passwordController,
                        label: 'Wachtwoord',
                        icon: Icons.lock_outline,
                        obscure: _obscurePassword,
                        suffixIcon:
                            _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                        onSuffixIconTap: () => setState(() => _obscurePassword = !_obscurePassword),
                        textInputAction: isRegister ? TextInputAction.next : TextInputAction.done,
                        autofillHints: isRegister ? ['new-password'] : ['password'],
                        error: _passwordError,
                        onSubmitted: (_) {
                          if (!isRegister) _submit();
                        },
                      ),
                      if (isRegister) ...[
                        const SizedBox(height: 16),
                        AppTextField(
                          controller: _confirmController,
                          label: 'Herhaal wachtwoord',
                          icon: Icons.lock_reset,
                          obscure: true,
                          textInputAction: TextInputAction.done,
                          autofillHints: const ['new-password'],
                          error: _confirmError,
                          onSubmitted: (_) => _submit(),
                        ),
                      ],
                      if (_formError != null) ...[
                        const SizedBox(height: 16),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.errorContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.error_outline, color: theme.colorScheme.onErrorContainer),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _formError!,
                                  style: theme.textTheme.bodyMedium
                                      ?.copyWith(color: theme.colorScheme.onErrorContainer),
                                ),
                              ),
                            ],
                          ),
                        ),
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

/// Wachtwoord vergeten (API.md §3 v0.1.4): e-mailadres → `request`.
///
/// Het antwoord is per contract **altijd hetzelfde** (anti-lek), dus de
/// dialoog toont na verzenden altijd "check je inbox" — of het adres bestond
/// of niet. De reset-link in de e-mail opent de app op het reset-scherm.
class _ForgotPasswordDialog extends StatefulWidget {
  const _ForgotPasswordDialog({required this.auth, this.initialEmail});

  final AuthService auth;
  final String? initialEmail;

  @override
  State<_ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<_ForgotPasswordDialog> {
  final _emailController = TextEditingController();
  String? _error;
  bool _sending = false;
  bool _sent = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialEmail != null) {
      _emailController.text = widget.initialEmail!;
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  bool _validEmail(String? email) {
    final value = (email ?? '').trim();
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value);
  }

  Future<void> _send() async {
    final email = _emailController.text.trim();
    if (!_validEmail(email)) {
      setState(() => _error = 'Voer een geldig e-mailadres in.');
      return;
    }
    setState(() {
      _error = null;
      _sending = true;
    });
    try {
      // Altijd hetzelfde antwoord (anti-lek) → toon daarna "check je inbox".
      await widget.auth.requestPasswordReset(email);
      if (!mounted) return;
      setState(() {
        _sent = true;
        _sending = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _sending = false;
        });
      }
    } on NetworkException {
      if (mounted) {
        setState(() {
          _error = 'Gateway niet bereikbaar — check de server-URL in de instellingen (⚙).';
          _sending = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Iets ging mis. Probeer het opnieuw.';
          _sending = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Wachtwoord vergeten?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_sent) ...[
            Text(
              'Geef het e-mailadres van je account. Als het adres bekend '
              'is, sturen we een link om je wachtwoord te resetten.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            AppTextField(
              controller: _emailController,
              label: 'E-mail',
              icon: Icons.email_outlined,
              hint: 'jouw@voorbeeld.be',
              keyboardType: TextInputType.emailAddress,
              autofillHints: const ['email'],
              error: _error,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _send(),
            ),
          ] else
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(Icons.mark_email_read,
                      color: theme.colorScheme.onPrimaryContainer),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Check je inbox — als dit e-mailadres aan een account '
                      'is gekoppeld, is er een e-mail met een resetlink '
                      'gestuurd.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
      actions: [
        if (!_sent)
          TextButton(
            onPressed: _sending ? null : () => Navigator.of(context).pop(),
            child: const Text('Annuleren'),
          ),
        if (!_sent)
          FilledButton.icon(
            onPressed: _sending ? null : _send,
            icon: _sending
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.send),
            label: Text(_sending ? 'Versturen…' : 'Verstuur resetlink'),
          ),
        if (_sent)
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Sluiten'),
          ),
      ],
    );
  }
}
