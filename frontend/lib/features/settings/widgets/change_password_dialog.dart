import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/validators/validators.dart';
import 'package:frontend/core/widgets/app_form_sheet.dart';
import 'package:frontend/core/widgets/app_password_field.dart';
import 'package:frontend/core/widgets/error_box.dart';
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
  final _formKey = GlobalKey<FormState>();
  final _oldController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _working = false;
  String? _formError;

  @override
  void dispose() {
    _oldController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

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
    // Bottom sheet (niet AlertDialog): met het open toetsenbord blijft
    // [AppFormSheet] binnen het zichtbare venster, een dialog zou vastschuiven.
    return AppFormSheet(
      title: 'Wachtwoord wijzigen',
      subtitle: 'Oud, nieuw en bevestigd — min. 8 tekens.',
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
      child: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppPasswordField(
              controller: _oldController,
              label: 'Huidig wachtwoord',
              validator: Validators.required(
                  message: 'Het oude wachtwoord is verplicht.'),
            ),
            const SizedBox(height: 16),
            AppPasswordField(
              controller: _newController,
              label: 'Nieuw wachtwoord',
              // Zinloze wijziging blokkeren (ook in de backend, API.md §3):
              // nieuw = oud is geen wijziging.
              validator: Validators.compose([
                Validators.password(
                  requiredMessage: 'Het nieuwe wachtwoord is verplicht.',
                  tooShortMessage: 'Minimaal 8 tekens.',
                ),
                Validators.notEqualTo(_oldController,
                    message: 'Moet verschillen van het huidige wachtwoord.'),
              ]),
            ),
            const SizedBox(height: 16),
            AppPasswordField(
              controller: _confirmController,
              label: 'Nieuw wachtwoord (bevestiging)',
              onSubmitted: (_) => _submit(),
              validator: Validators.confirmPassword(_newController,
                  requiredMessage: 'Bevestig het nieuwe wachtwoord.'),
            ),
            if (_formError != null) ...[
              const SizedBox(height: 16),
              ErrorBox(message: _formError!),
            ],
          ],
        ),
      ),
    );
  }
}
