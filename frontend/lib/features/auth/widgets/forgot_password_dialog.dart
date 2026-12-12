import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_text_field.dart';

import '../services/auth_service.dart';

/// Wachtwoord vergeten (API.md §3 v0.1.4 + v0.1.8).
///
/// Fase 1: e-mailadres → `request`. Het antwoord is per contract
/// **altijd hetzelfde** (anti-lek), dus de dialoog toont na verzenden
/// altijd "check je inbox" — of het adres bestond of niet.
///
/// Fase 2 (v0.1.8): de e-mail bevat de resetlink, een QR-code én een
/// **6-cijferige code**. De dialoog toont nu een code-veld. De
/// **code en het e-mailadres (fase 1) samen** vormen de machtiging:
/// `POST /verify-code` accepteert de code alleen als ze tot dit adres
/// hoort en geeft dan een **token** terug (dezelfde machtigingsvorm als
/// de link/QR). De caller opent met die token het "nieuw
/// wachtwoord"-scherm. Een onjuiste code of een code van een ander adres
/// blijft in de dialoog met de Nederlandse foutmelding.
class ForgotPasswordDialog extends StatefulWidget {
  const ForgotPasswordDialog({
    super.key,
    required this.auth,
    this.initialEmail,
    required this.onDone,
  });

  /// De auth-service (API.md §3) — doet de echte calls.
  final AuthService auth;

  /// Optioneel: een geldig e-mailadres uit het loginscherm prefilled.
  final String? initialEmail;

  /// Wordt aangeroepen bij sluiten: `null` = geannuleerd; met een waarde =
  /// de **token** die de server heeft gemint na de geslaagde code-check
  /// (code + e-mailadres) — de caller opent het reset-scherm met die token
  /// (zelfde machtigingsvorm als de deep-link/QR).
  final ValueChanged<String?> onDone;

  @override
  State<ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<ForgotPasswordDialog> {
  final _emailController = TextEditingController();
  final _codeController = TextEditingController();
  String? _error;
  String? _codeError;
  bool _sending = false;
  bool _sent = false;
  bool _verifying = false;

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
    _codeController.dispose();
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

  /// Code + e-mailadres checken (API.md v0.1.8): de server accepteert de
  /// code alleen als ze tot <b>dit</b> e-mailadres hoort, en geeft op
  /// succes een **token** terug (zelfde machtigingsvorm als de link/QR).
  /// Die token gaan we door naar het reset-scherm. Fout (400/404/410/409)
  /// → Nederlandse melding in de dialoog, de user kan opnieuw proberen.
  Future<void> _verifyCode() async {
    final code = _codeController.text.trim();
    final email = _emailController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _codeError = 'Voer de 6-cijferige code uit de e-mail in.');
      return;
    }
    setState(() {
      _codeError = null;
      _verifying = true;
    });
    try {
      final token = await widget.auth.verifyPasswordResetCode(email, code);
      if (!mounted) return;
      setState(() => _verifying = false);
      widget.onDone(token);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _codeError = e.message;
          _verifying = false;
        });
      }
    } on NetworkException {
      if (mounted) {
        setState(() {
          _codeError = 'Gateway niet bereikbaar — check de server-URL in de instellingen (⚙).';
          _verifying = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _codeError = 'Iets ging mis. Probeer het opnieuw.';
          _verifying = false;
        });
      }
    }
  }

  /// De code mag alleen uit cijfers bestaan, max 6 (v0.1.8).
  String? _filterCode(String oldValue, String newValue) {
    final digits = newValue.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 6) return digits.substring(0, 6);
    return null; // accept
  }

  void _close() {
    widget.onDone(null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Wachtwoord vergeten?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_sent) ...[
              Text(
                'Geef het e-mailadres van je account. Als het adres bekend '
                'is, sturen we een e-mail met een link, een QR-code én een '
                '6-cijferige code om je wachtwoord te resetten.',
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
            ] else ...[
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
                        'is gekoppeld, is er een e-mail gestuurd met een '
                        'resetlink, een QR-code én een 6-cijferige code.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // Code-veld (v0.1.8): alleen cijfers, max 6 — via
              // _filterCode, want AppTextField heeft geen inputFormatters.
              TextField(
                controller: _codeController,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                onChanged: (value) {
                  final filtered = _filterCode(_codeController.text, value);
                  if (filtered != null) {
                    _codeController.text = filtered;
                    _codeController.selection =
                        TextSelection.collapsed(offset: filtered.length);
                  }
                  setState(() {
                    _codeError = null;
                  });
                },
                onSubmitted: (_) => _verifyCode(),
                decoration: InputDecoration(
                  labelText: '6-cijferige code uit de e-mail',
                  helperText: _codeError == null ? 'bijv. 482913' : null,
                  errorText: _codeError,
                  prefixIcon: const Icon(Icons.pin_outlined),
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (!_sent)
          TextButton(
            onPressed: _sending ? null : _close,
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
        if (_sent) ...[
          TextButton(
            onPressed: _verifying ? null : _close,
            child: const Text('Sluiten'),
          ),
          FilledButton.icon(
            onPressed: _verifying ? null : _verifyCode,
            icon: _verifying
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.lock_reset),
            label: const Text('Wachtwoord wijzigen'),
          ),
        ],
      ],
    );
  }
}
