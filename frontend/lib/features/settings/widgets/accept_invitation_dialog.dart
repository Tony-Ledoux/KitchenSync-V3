import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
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
  final _emailController = TextEditingController();
  final _codeController = TextEditingController();

  bool _accepting = false;
  String? _emailError;
  String? _codeError;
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

  bool _validEmail(String? email) {
    final value = (email ?? '').trim();
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value);
  }

  Future<void> _accept() async {
    final email = _emailController.text.trim();
    final code = _codeController.text.trim();
    final errors = <String?>[
      _validEmail(email) ? null : 'Voer het e-mailadres uit de uitnodigings-e-mail in.',
      RegExp(r'^\d{6}$').hasMatch(code) ? null : 'Voer de 6-cijferige code uit de e-mail in.',
    ];
    if (errors.any((e) => e != null)) {
      setState(() {
        _emailError = errors[0];
        _codeError = errors[1];
        _formError = null;
      });
      return;
    }

    setState(() {
      _emailError = null;
      _codeError = null;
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

  /// De code mag alleen uit cijfers bestaan, max 6 (zelfde als de
  /// reset-dialoog; AppTextField heeft geen inputFormatters).
  String? _filterCode(String oldValue, String newValue) {
    final digits = newValue.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 6) return digits.substring(0, 6);
    return null; // accept
  }

  void _close() {
    Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Ik heb een uitnodiging'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Vul het e-mailadres waar de uitnodiging naar is gestuurd en '
              'de 6-cijferige code uit die e-mail in. Je wordt als lid aan '
              'dat huishouden toegevoegd — met je ingelogde account.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            AppTextField(
              controller: _emailController,
              label: 'E-mailadres uit de uitnodiging',
              icon: Icons.email_outlined,
              hint: 'jouw@voorbeeld.be',
              keyboardType: TextInputType.emailAddress,
              autofillHints: const ['email'],
              error: _emailError,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 16),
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
              onSubmitted: (_) => _accept(),
              decoration: InputDecoration(
                labelText: '6-cijferige code uit de e-mail',
                helperText: _codeError == null ? 'bijv. 482913' : null,
                errorText: _codeError,
                prefixIcon: const Icon(Icons.pin_outlined),
                border: OutlineInputBorder(),
              ),
            ),
            if (_formError != null) ...[
              const SizedBox(height: 16),
              Text(
                _formError!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 13,
                ),
              ),
            ],
          ],
        ),
      ),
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
    );
  }
}
