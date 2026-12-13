import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/settings/services/household_service.dart';

/// Dialoog om een lid uit te nodigen (API.md §3, v0.1.1:
/// `POST /auth/households/{id}/invitations`, OWNER or MEMBER):
/// **e-mail** (verplicht) + optionele **noot**. De server stuurt een
/// uitnodigings-e-mail (best-effort, TTL 72 h); retour
/// `{invitationId, email, expiresAt}`. Fouten: `400` onjuiste e-mail,
/// `409 CONFLICT` "adres is al lid" — beide tonen we in de dialoog.
class InviteDialog extends StatefulWidget {
  const InviteDialog({super.key, required this.service, required this.householdId});

  final HouseholdService service;
  final String householdId;

  @override
  State<InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<InviteDialog> {
  final _emailController = TextEditingController();
  final _noteController = TextEditingController();
  bool _working = false;
  String? _emailError;
  String? _formError;

  @override
  void dispose() {
    _emailController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _emailController.text.trim();
    if (email.isEmpty) {
      setState(() => _emailError = 'E-mailadres is verplicht.');
      return;
    }
    // Lokale vorm-check (de server valideert net zo; API.md §3 `400`).
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _emailError = 'Dat lijkt geen geldig e-mailadres.');
      return;
    }

    setState(() {
      _formError = null;
      _working = true;
    });
    try {
      final note = _noteController.text.trim();
      await widget.service.inviteMember(
        widget.householdId,
        email,
        note: note.isEmpty ? null : note,
      );
      if (!mounted) return;
      // Sluit; de roepende pagina ververs de uitnodigingenlijst en toont
      // de bevestiging (zelfde patroon als CreateHouseholdDialog).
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
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Lid uitnodigen'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Ontvanger krijgt een e-mail met een uitnodigingslink '
            '(72 uur geldig). Bestaand account → lidmaatschap wordt '
            'gekkoppeld; nieuw adres → direct registreren.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          AppTextField(
            controller: _emailController,
            label: 'E-mailadres',
            icon: Icons.alternate_email,
            hint: 'naam@voorbeeld.be',
            error: _emailError,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.email],
            onSubmitted: (_) => _submit(),
            onChanged: (value) {
              if (_emailError != null) setState(() => _emailError = null);
            },
          ),
          const SizedBox(height: 16),
          AppTextField(
            controller: _noteController,
            label: 'Noot (optioneel)',
            icon: Icons.sticky_note_2_outlined,
            hint: 'bijv. "Kom je meekoken?"',
            maxLines: 2,
          ),
          if (_formError != null) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Icon(Icons.error_outline,
                    size: 18, color: theme.colorScheme.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _formError!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              ],
            ),
          ],
        ],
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
              : const Icon(Icons.send),
          label: const Text('Uitnodigen'),
        ),
      ],
    );
  }
}
