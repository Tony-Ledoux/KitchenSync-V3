import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_text_field.dart';

import '../services/auth_service.dart';

/// Wachtwoord vergeten (API.md §3 v0.1.4): e-mailadres → `request`.
///
/// Het antwoord is per contract **altijd hetzelfde** (anti-lek), dus de
/// dialoog toont na verzenden altijd "check je inbox" — of het adres bestond
/// of niet. De reset-link in de e-mail opent de app op het reset-scherm
/// (deep link, zie [ResetLink]).
class ForgotPasswordDialog extends StatefulWidget {
  const ForgotPasswordDialog({
    super.key,
    required this.auth,
    this.initialEmail,
  });

  /// De auth-service (API.md §3) — doet de echte call.
  final AuthService auth;

  /// Optioneel: een geldig e-mailadres uit het loginscherm prefilled.
  final String? initialEmail;

  @override
  State<ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<ForgotPasswordDialog> {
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
