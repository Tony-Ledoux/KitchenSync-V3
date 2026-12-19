import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/validators/validators.dart';
import 'package:frontend/core/widgets/app_form_sheet.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/auth/services/auth_service.dart';

/// E-mailadres wijzigen via verificatie (API.md §3, v0.1.13).
///
/// Twee stappen in één dialoog:
///
/// 1. **Nieuw adres** — de server checkt direct of het adres al in gebruik
///    is (`409 CONFLICT`, zichtbaar in de dialoog) en stuurt anders een
///    verificatie-e-mail met link + 6-cijferige code naar het **nieuwe**
///    adres (melding "wijziging is aangevraagd naar dit adres").
/// 2. **Code** — de 6-cijferige code uit de e-mail invoeren; de server
///    bevestigt daarna de wijziging (éénmalige token, deep-link en code
///    zijn dezelfde machtigingsvorm).
///
/// Teruggegeven `true` = wijziging bevestigd (de [AuthService] heeft de
/// sessie al bijgewerkt); `null`/`false` = geannuleerd of fout.
class EmailChangeDialog extends StatefulWidget {
  const EmailChangeDialog({
    super.key,
    required this.auth,
    required this.currentEmail,
  });

  /// De auth-service (aanspreekpunt voor alle drie de calls; de sessie
  /// wordt na bevestiging al bijgewerkt).
  final AuthService auth;

  /// Het huidige adres — voor context in de kop ("van X wijzen naar …").
  final String currentEmail;

  /// `true` als de wijziging is bevestigd, anders `null`.
  ///
  /// Bottom sheet (niet AlertDialog): met het open toetsenbord blijft de
  /// sheet binnen het zichtbare venster, een dialog zou vastschuiven.
  static Future<bool?> show(BuildContext context, AuthService auth,
          String currentEmail) =>
      showModalBottomSheet<bool>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => EmailChangeDialog(
          auth: auth,
          currentEmail: currentEmail,
        ),
      );

  @override
  State<EmailChangeDialog> createState() => _EmailChangeDialogState();
}

class _EmailChangeDialogState extends State<EmailChangeDialog> {
  final _formKey = GlobalKey<FormState>();
  final _newEmailCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();

  /// Stap 0 = nieuw adres, stap 1 = code uit de e-mail.
  int _step = 0;

  bool _busy = false;
  String? _error;

  /// Melding van de server na het versturen ("verificatie-e-mail is
  /// gestuurd naar …") — toont de user wat er naar welk adres ging.
  String? _requestMessage;

  @override
  void dispose() {
    _newEmailCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  // ── Stap 0: nieuw adres aanvragen ──────────────────────────────────

  Future<void> _request() async {
    if (!_formKey.currentState!.validate()) return;
    final newEmail = _newEmailCtrl.text.trim();
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final message = await widget.auth.requestEmailChange(newEmail);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _requestMessage = message;
        _step = 1;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      // 409 CONFLICT (adres al in gebruik) en 400 (zelfde adres) komen
      // hier als Nederlandse melding — direct zichtbaar in de dialoog.
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'De aanvraag kon niet verwerkt worden. Probeer het opnieuw.';
      });
    }
  }

  // ── Stap 1: code checken + wijziging bevestigen ────────────────────

  Future<void> _verifyAndConfirm() async {
    if (!_formKey.currentState!.validate()) return;
    final newEmail = _newEmailCtrl.text.trim();
    final code = _codeCtrl.text.trim();
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final token =
          await widget.auth.verifyEmailChangeCode(newEmail, code);
      // Zelfde machtigingsvorm als de deep link: één bevestiging.
      await widget.auth.confirmEmailChange(token);
      if (!mounted) return;
      setState(() => _busy = false);
      // Sessie is al bijgewerkt (confirmEmailChange) → pop met succes.
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      // Onbekende code / code van ander adres (404), verlopen (410),
      // al gebruikt (409), adres intussen ingepakt (409) — Nederlandse
      // melding uit de server, direct in de dialoog.
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'De wijziging kon niet worden bevestigd. Probeer het opnieuw.';
      });
    }
  }

  /// Stap 1 → stap 0 (ander adres proberen, óf opnieuw versturen met
  /// hetzelfde adres — de server vervangt dan het actieve verzoek).
  void _backToAddress() {
    setState(() {
      _step = 0;
      _error = null;
      _requestMessage = null;
      _codeCtrl.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    // Bottom sheet (niet AlertDialog): met het open toetsenbord blijft
    // [AppFormSheet] binnen het zichtbare venster, een dialog zou vastschuiven.
    return AppFormSheet(
      title:
          _step == 0 ? 'E-mailadres wijzigen' : 'Verificatie-code invoeren',
      subtitle: _step == 0
          ? 'Jouw account staat nu op ${widget.currentEmail}. '
              'Voer het nieuwe adres in — je krijgt daar een e-mail met '
              'een code en een link om de wijziging te bevestigen.'
          : _requestMessage,
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Annuleren'),
        ),
        _step == 0
            ? FilledButton(
                onPressed: _busy ? null : _request,
                child: _busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Verificatie-e-mail versturen'),
              )
            : FilledButton(
                onPressed: _busy ? null : _verifyAndConfirm,
                child: _busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Verifiëren en wijzigen'),
              ),
      ],
      child: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_step == 0)
              AppTextField(
                controller: _newEmailCtrl,
                label: 'Nieuw e-mailadres',
                icon: Icons.alternate_email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                error: _error,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                onSubmitted: (_) => _request(),
                validator: Validators.email(),
              )
            else
              AppTextField(
                controller: _codeCtrl,
                label: '6-cijferige code',
                icon: Icons.pin,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                error: _error,
                helper: 'De code uit de e-mail op ${_newEmailCtrl.text.trim()}.',
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                onSubmitted: (_) => _verifyAndConfirm(),
                validator: Validators.sixDigitCode(
                    message: 'Vul de 6-cijferige code uit de e-mail in.'),
              ),
            if (_step == 1) ...[
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _busy ? null : _backToAddress,
                  child: const Text('Ander adres / opnieuw versturen'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
