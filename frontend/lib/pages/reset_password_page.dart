import 'dart:async';

import 'package:flutter/material.dart';

import '../data/api_exception.dart';
import '../services/auth_service.dart';
import '../widgets/app_button.dart';
import '../widgets/app_logo.dart';
import '../widgets/app_snackbar.dart';
import '../widgets/app_text_field.dart';

/// Wachtwoord-reset-scherm (API.md §3, v0.1.4).
///
/// Bereikt via de link uit de reset-e-mail: web opent deze URL, Android
/// ontvangt een intent — in beide gevallen is [initialToken] gevuld en toont
/// het scherm direct "nieuw wachtwoord invoeren" (de gewenste UX: "als op de
/// link geklikt wordt kan de gebruiker onmiddellijk een wachtwoord ingeven").
///
/// [initialToken] == null → handmatige modus: leeg token-veld; de gebruiker
/// plakt de token/link zelf in (ook de fallback als de deep link niet
/// doorgeleidt of de token afgekapt is).
///
/// **v0.1.5:** de link wordt eerst geverifieerd (read-only status-endpoint) —
/// een al-gebruikte of verlopen link toont de fout **vóór**dat de gebruiker
/// een nieuw wachtwoord intypt (geen wachtwoordvelden, geen submit-knop).
///
/// **v0.1.6:** het token-veld staat **altijd** (deep-link: geprefilled en
/// bewerkbaar; handmatig: leeg), direct **onder** de status-/info-balk —
/// de gebruiker kan een foutieve token corrigeren én herchecken (Enter)
/// zonder opnieuw een link aan te vragen. De wachtwoordvelden + reset-knop
/// openen pas weer zodra de ingevulde token de statuscheck doorstaat.
///
/// Na succes roept het scherm [onDone] aan (app gaat terug naar login;
/// de user logt in met het nieuwe wachtwoord).
class ResetPasswordPage extends StatefulWidget {
  const ResetPasswordPage({
    super.key,
    required this.auth,
    this.initialToken,
    required this.onDone,
  });

  final AuthService auth;
  final String? initialToken;

  /// Wordt aangeroepen na succes (→ loginscherm) of annuleren.
  final VoidCallback onDone;

  @override
  State<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends State<ResetPasswordPage> {
  final _tokenController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _obscure = true;
  bool _submitting = false;

  String? _tokenError;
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
    // De deep-link token prefilled (handmatige modus = leeg veld).
    _tokenController.text = widget.initialToken ?? '';
    // Deep link: link direct verifiëren (API.md v0.1.5) — een al-gebruikte
    // of verlopen link moet de fout tonen vóór invoer van het wachtwoord.
    if (widget.initialToken != null) {
      unawaited(_checkTokenStatus());
    }
  }

  @override
  void dispose() {
    _tokenController.dispose();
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

  /// De token is de laaste path-segment: {base}/reset-password/{token}.
  /// Werkt of de gebruiker nu de volledige link of alleen de token plakt.
  String? _extractToken(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;
    final index = value.lastIndexOf('/reset-password/');
    if (index >= 0) {
      final tail = value.substring(index + '/reset-password/'.length);
      final slash = tail.lastIndexOf('/');
      return (slash >= 0 ? tail.substring(slash + 1) : tail).trim();
    }
    return value;
  }

  /// Read-only statuscheck (API.md v0.1.5): `204` = geldige link.
  /// `404`/`410`/`409` komen binnen als [ApiException] met de Nederlandse
  /// melding (zelfde als bij confirm) → [_tokenInvalid] zet de
  /// wachtwoordvelden af. Een netwerkfout blokkeert niet hard (gebruiker
  /// kan alsnog proberen — confirm faalt dan op dezelfde manier).
  ///
  /// v0.1.6: de token komt altijd uit het (bewerkbare) veld — de deep-link
  /// token is bij start geprefilled, dus dezelfde codepaden voor beide modi.
  Future<void> _checkTokenStatus() async {
    final token = _extractToken(_tokenController.text);
    if (token == null || token.isEmpty) return;
    setState(() {
      _checkingToken = true;
      _statusError = null;
    });
    try {
      await widget.auth.checkPasswordResetStatus(token);
      if (!mounted) return;
      setState(() {
        _checkingToken = false;
        _tokenInvalid = false;
        _statusError = null;
        _tokenError = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      // De melding staat in de rode foutbalk (één plek, handmatig óf deep link).
      setState(() {
        _checkingToken = false;
        _tokenInvalid = true;
        _statusError = e.message;
        _tokenError = null;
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
    // Defensief: een ongeldige link levert géén credentials in (de
    // submit-knop is in de UI al verborgen).
    if (_tokenInvalid) return;
    final token = _extractToken(_tokenController.text);
    final password = _passwordController.text;
    // v0.1.6: het token-veld is nu altijd (bewerkbaar) aanwezig → de
    // token mag in beide modi niet leeg zijn bij submit.
    final errors = <String?>[
      (token == null || token.isEmpty ? 'Plak de link of token uit de e-mail.' : null),
      _validatePassword(password),
      _validateConfirm(_confirmController.text),
    ];
    if (errors.any((e) => e != null)) {
      setState(() {
        _tokenError = errors.first;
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
      await widget.auth.confirmPasswordReset(token!, password);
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

  /// Rode foutbalk met de Nederlandse API-melding (API.md §1.1): gebruikt
  /// door zowel de token-statusfout (v0.1.5) als de confirm-fout.
  Widget _errorBox(String message) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline,
              color: theme.colorScheme.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final manualMode = widget.initialToken == null;

    return Scaffold(
      appBar: manualMode
          ? AppBar(
              title: const Text('Wachtwoord resetten'),
              leading: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: _submitting ? null : widget.onDone,
              ),
            )
          : null,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AppLogo(showName: true),
                  const SizedBox(height: 16),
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

                  // Statusfout (v0.1.5: al gebruikt/verlopen/onbekend, óf
                  // gateway niet bereikbaar) — Nederlandse API-melding,
                  // **boven** het token-veld (v0.1.6: de gebruiker corrigeert
                  // de token direct daaronder).
                  if (_statusError != null) ...[
                    _errorBox(_statusError!),
                    const SizedBox(height: 16),
                  ],

                  // Token-veld (v0.1.6): **altijd** zichtbaar — deep-link:
                  // geprefilled én bewerkbaar, handmatig: leeg. Enter →
                  // statuscheck; een nieuwe token zet eerdere fouten te niet.
                  AppTextField(
                    controller: _tokenController,
                    label: 'Reset-link of token uit de e-mail',
                    icon: Icons.link,
                    hint: 'bijv. http://…/reset-password/…',
                    textInputAction: TextInputAction.next,
                    error: _tokenError,
                    // Enter/Next → link verifiëren (API.md v0.1.5): de fout
                    // staat dan al vóór invoer van het nieuwe wachtwoord.
                    onSubmitted: (_) => _checkTokenStatus(),
                    // Nieuwe token in het veld → eerdere status-fout geldt
                    // niet meer (de gebruiker past de link/token aan).
                    onChanged: (_) => setState(() {
                      _tokenInvalid = false;
                      _statusError = null;
                      _tokenError = null;
                    }),
                  ),
                  const SizedBox(height: 16),

                  if (_tokenInvalid) ...[
                    // Ongeldige link: géén wachtwoordvelden en géén
                    // reset-knop — de fout is vóór invoer van credentials.
                    // Het token-veld staat erboven: een nieuwe token invoeren
                    // + Enter heropent de wachtwoordvelden (v0.1.6).
                    AppButton(
                      label: 'Terug naar inloggen',
                      icon: Icons.login,
                      onPressed: widget.onDone,
                    ),
                  ] else ...[
                    AppTextField(
                      controller: _passwordController,
                      label: 'Nieuw wachtwoord',
                      icon: Icons.lock_outline,
                      obscure: _obscure,
                      suffixIcon: _obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      onSuffixIconTap: () => setState(() => _obscure = !_obscure),
                      textInputAction: TextInputAction.next,
                      autofillHints: const ['new-password'],
                      error: _passwordError,
                      onSubmitted: (_) =>
                          setState(() => _passwordError = _validatePassword(_passwordController.text)),
                    ),
                    const SizedBox(height: 16),
                    AppTextField(
                      controller: _confirmController,
                      label: 'Herhaal nieuw wachtwoord',
                      icon: Icons.lock_reset,
                      obscure: true,
                      textInputAction: TextInputAction.done,
                      autofillHints: const ['new-password'],
                      error: _confirmError,
                      onSubmitted: (_) =>
                          setState(() => _confirmError = _validateConfirm(_confirmController.text)),
                    ),

                    if (_formError != null) ...[
                      const SizedBox(height: 16),
                      _errorBox(_formError!),
                    ],
                    const SizedBox(height: 24),

                    // Ook uitgeschakeld tijdens de statuscheck (deep link),
                    // zodat er niet tegelijk wordt ingediend en gecheckt.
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
