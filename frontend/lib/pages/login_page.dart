import 'package:flutter/material.dart';

import 'settings_page.dart';
import '../widgets/app_button.dart';
import '../widgets/app_text_field.dart';

/// Login-scherm (visueel, nog geen API-koppeling).
///
/// Twee modi: **inloggen** (e-mail + wachtwoord) en **registreren**
/// (e-mail + wachtwoord + herhaal). "Vergeten wachtwoord" en de
/// huishoudens-picker na login komen zodra de API wordt aangesloten
/// (API: `POST /auth/login` → `{accessToken, refreshToken, user, households[]}`).
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.onLoggedIn});

  /// Wordt aangeroepen na (visueel) succesvolle login — navigatie-naar
  /// wordt daar bepaald, niet hier.
  final VoidCallback? onLoggedIn;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

enum _LoginMode { login, register }

class _LoginPageState extends State<LoginPage> {
  _LoginMode _mode = _LoginMode.login;

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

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
    if (confirm != _passwordController.text) return 'Wachtwoorden komen niet overeen.';
    return null;
  }

  void _submit() {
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

    // Visueel: simuleer een korte laadtijd, meld daarna succes.
    // Later vervangen door de echte auth-call (docs/API.md §3).
    setState(() => _submitting = true);
    Future<void>.delayed(const Duration(seconds: 1), () {
      if (!mounted) return;
      setState(() => _submitting = false);
      widget.onLoggedIn?.call();
    });
  }

  void _openSettings() {
    // Instellingen zijn vóór aanmelden bereikbaar (o.a. om de server-URL
    // in te stellen) — terug met Navigator.pop.
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const SettingsPage(),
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
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      isRegister ? Icons.person_add_alt_1 : Icons.restaurant_menu,
                      size: 56,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 16),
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
                      onSubmitted: (_) => setState(() => _emailError = _validateEmail(_emailController.text)),
                    ),
                    const SizedBox(height: 16),

                    AppTextField(
                      controller: _passwordController,
                      label: 'Wachtwoord',
                      icon: Icons.lock_outline,
                      obscure: _obscurePassword,
                      suffixIcon: _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      onSuffixIconTap: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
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
                      onPressed: _submit,
                    ),
                    const SizedBox(height: 16),

                    if (_mode == _LoginMode.login)
                      TextButton(
                        onPressed: () => setState(() => _formError = 'Nog niet geïmplementeerd — dit komt met de API-koppeling.'),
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
                          onPressed: () =>
                              _switchMode(isRegister ? _LoginMode.login : _LoginMode.register),
                          child: Text(isRegister ? 'Inloggen' : 'Registreren'),
                        ),
                      ],
                    ),
                  ],
                ),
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
