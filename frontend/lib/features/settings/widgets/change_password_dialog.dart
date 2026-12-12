import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_password_field.dart';
import 'package:frontend/features/auth/services/auth_service.dart';

/// Dialoog om het wachtwoord te wijzigen (API.md §3: `POST /auth/me/password`):
/// oud + nieuw + bevestigd, lokale validatie, API-fout in de dialoog tonen.
/// Sluit na succes; de roepende pagina toont de bevestiging.
class ChangePasswordDialog extends StatefulWidget {
  const ChangePasswordDialog({super.key, required this.auth});

  final AuthService auth;

  @override
  State<ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<ChangePasswordDialog> {
  final _oldController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _working = false;
  String? _oldError;
  String? _newError;
  String? _confirmError;
  String? _formError;

  @override
  void dispose() {
    _oldController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  String? _validateOld(String value) {
    if (value.isEmpty) return 'Het oude wachtwoord is verplicht.';
    return null;
  }

  String? _validateNew(String value) {
    if (value.isEmpty) return 'Het nieuwe wachtwoord is verplicht.';
    if (value.length < 8) return 'Minimaal 8 tekens.';
    // Zinloze wijziging blokkeren (ook in de backend, API.md §3):
    // nieuw = oud is geen wijziging.
    if (value == _oldController.text) {
      return 'Moet verschillen van het huidige wachtwoord.';
    }
    return null;
  }

  String? _validateConfirm(String value) {
    if (value.isEmpty) return 'Bevestig het nieuwe wachtwoord.';
    if (value != _newController.text) return 'Wachtwoorden komen niet overeen.';
    return null;
  }

  Future<void> _submit() async {
    final errors = <String?>[
      _validateOld(_oldController.text),
      _validateNew(_newController.text),
      _validateConfirm(_confirmController.text),
    ];
    if (errors.any((e) => e != null)) {
      setState(() {
        _oldError = errors[0];
        _newError = errors[1];
        _confirmError = errors[2];
        _formError = null;
      });
      return;
    }

    setState(() {
      _formError = null;
      _working = true;
    });
    try {
      await widget.auth.changePassword(_oldController.text, _newController.text);
      if (!mounted) return;
      // Succes (204): sluit, bevestiging komt van de roepende pagina.
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _formError = e.message;
        _working = false;
      });
    } on NetworkException {
      if (!mounted) return;
      setState(() {
        _formError = 'Gateway niet bereikbaar — check de server-URL.';
        _working = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _formError = 'Iets ging mis. Probeer het opnieuw.';
        _working = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Wachtwoord wijzigen'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppPasswordField(
              controller: _oldController,
              label: 'Huidig wachtwoord',
              error: _oldError,
              onChanged: (value) {
                if (_oldError != null) setState(() => _oldError = null);
              },
            ),
            const SizedBox(height: 16),
            AppPasswordField(
              controller: _newController,
              label: 'Nieuw wachtwoord',
              error: _newError,
              onChanged: (value) {
                if (_newError != null) setState(() => _newError = null);
              },
            ),
            const SizedBox(height: 16),
            AppPasswordField(
              controller: _confirmController,
              label: 'Nieuw wachtwoord (bevestiging)',
              error: _confirmError,
              onSubmitted: (_) => _submit(),
              onChanged: (value) {
                if (_confirmError != null) setState(() => _confirmError = null);
              },
            ),
            if (_formError != null) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  Icon(Icons.error_outline,
                      size: 18, color: Theme.of(context).colorScheme.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _formError!,
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _working ? null : () => Navigator.of(context).pop(false),
          child: const Text('Annuleren'),
        ),
        FilledButton.icon(
          onPressed: _working ? null : _submit,
          icon: _working
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check),
          label: const Text('Wijzigen'),
        ),
      ],
    );
  }
}
