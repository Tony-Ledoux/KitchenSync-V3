import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/validators/validators.dart';
import 'package:frontend/core/widgets/app_form_sheet.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/core/widgets/error_box.dart';
import 'package:frontend/features/auth/services/auth_service.dart';

/// "Ik heb een uitnodiging" (API.md §3, v0.1.17) — acceptatie via
/// **6-cijferige code + e-mailadres**, zelfde binding-patroon als de
/// wachtwoord-reset (v0.1.8):
///
/// - De uitnodigings-e-mail bevat de deep link, een QR-code én een
///   6-cijferige code (naar het uitgenodigde adres).
/// - De dialoog vraagt het **e-mailadres** waar de uitnodiging naar is
///   gestuurd + de **code**. De server accepteert de code alleen als ze
///   tot dit adres hoort (code van ander adres → dezelfde `404`, géén leak).
/// - De acceptatie is **geauthenticeerd** (je moet ingelogd zijn — deze
///   dialoog staat in de instellingen en is daar alleen bereikbaar met
///   een sessie): de aanroeper wordt als MEMBER aan het uitgenodigde
///   huishouden toegevoegd. De server maakt géén account aan.
///
/// [onDone] wordt aangeroepen bij sluiten: `true` = acceptatie geslaagd,
/// `false`/`null` = geannuleerd of gefaald (dialoog blijft dan open met
/// de Nederlandse foutmelding).
class AcceptInvitationDialog extends StatefulWidget {
  const AcceptInvitationDialog({
    super.key,
    required this.auth,
    this.initialEmail,
  });

  final AuthService auth;

  /// Optioneel: het e-mailadres van het account prefilled (de code is
  /// naar een ander adres gestuurd, maar het account-adres is een goede
  /// startwaarde).
  final String? initialEmail;

  @override
  State<AcceptInvitationDialog> createState() => _AcceptInvitationDialogState();
}

class _AcceptInvitationDialogState extends State<AcceptInvitationDialog> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _codeController = TextEditingController();

  bool _accepting = false;
  String? _formError;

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

  Future<void> _accept() async {
    if (!_formKey.currentState!.validate()) return;
    final email = _emailController.text.trim();
    final code = _codeController.text.trim();

    setState(() {
      _formError = null;
      _accepting = true;
    });
    try {
      await widget.auth.acceptInvitation(email: email, code: code);
      if (!mounted) return;
      // Sessie is aangevuld (het uitgenodigde huishouden is actief).
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _formError = e.message;
          _accepting = false;
        });
      }
    } on NetworkException {
      if (mounted) {
        setState(() {
          _formError =
              'Gateway niet bereikbaar — check de server-URL in de instellingen (⚙).';
          _accepting = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _formError = 'Iets ging mis. Probeer het opnieuw.';
          _accepting = false;
        });
      }
    }
  }

  void _close() {
    Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    // Bottom sheet (niet AlertDialog): met het open toetsenbord blijft
    // [AppFormSheet] binnen het zichtbare venster, een dialog zou vastschuiven.
    return AppFormSheet(
      title: 'Ik heb een uitnodiging',
      subtitle:
          'Vul het e-mailadres waar de uitnodiging naar is gestuurd en '
          'de 6-cijferige code uit die e-mail in. Je wordt als lid aan '
          'dat huishouden toegevoegd — met je ingelogde account.',
      actions: [
        TextButton(
          onPressed: _accepting ? null : _close,
          child: const Text('Annuleren'),
        ),
        FilledButton.icon(
          onPressed: _accepting ? null : _accept,
          icon: _accepting
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check_circle_outline),
          label: Text(_accepting ? 'Accepteren…' : 'Uitnodiging accepteren'),
        ),
      ],
      child: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppTextField(
              controller: _emailController,
              label: 'E-mailadres uit de uitnodiging',
              icon: Icons.email_outlined,
              hint: 'jouw@voorbeeld.be',
              keyboardType: TextInputType.emailAddress,
              autofillHints: const ['email'],
              textInputAction: TextInputAction.next,
              validator: Validators.email(
                requiredMessage:
                    'Voer het e-mailadres uit de uitnodigings-e-mail in.',
                invalidMessage:
                    'Voer het e-mailadres uit de uitnodigings-e-mail in.',
              ),
            ),
            const SizedBox(height: 16),
            // Code-veld: alleen cijfers, max 6 (inputFormatters).
            AppTextField(
              controller: _codeController,
              label: '6-cijferige code uit de e-mail',
              icon: Icons.pin_outlined,
              helper: 'bijv. 482913',
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              onSubmitted: (_) => _accept(),
              validator: Validators.sixDigitCode(),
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
