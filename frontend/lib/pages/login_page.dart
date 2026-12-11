import 'package:flutter/material.dart';

import 'settings_page.dart';
import '../data/api_exception.dart';
import '../services/auth_service.dart';
import '../widgets/app_button.dart';
import '../widgets/app_logo.dart';
import '../widgets/app_text_field.dart';

/// Login-scherm (API-koppeling: `docs/API.md` §3).
///
/// Twee modi: **inloggen** (e-mail + wachtwoord) en **registreren**
/// (e-mail + wachtwoord + herhaal; registreert én logt direct in).
/// "Vergeten wachtwoord" volgt nog — de backend heeft dat endpoint nog niet
/// (API.md §3 noemt het niet; wél `POST /auth/me/password` na aanmelding).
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
                          onPressed: () => setState(
                              () => _formError = 'Nog niet geïmplementeerd — dit komt met een backend-endpoint.'),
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
