import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/auth/services/auth_service.dart';

/// Dialoog om een nieuw huishouden aan te maken (API.md §3:
/// `POST /auth/households`, v0.1.3): naam + lokale validatie, API-fout
/// in de dialoog tonen. Retour = login-payload (tokens voor het nieuwe
/// huishouden, aanmaker = OWNER) — de [AuthService] werkt de sessie
/// al bij; de roepende pagina toont de bevestiging (zelfde patroon als
/// [ChangePasswordDialog]).
class CreateHouseholdDialog extends StatefulWidget {
  const CreateHouseholdDialog({super.key, required this.auth});

  final AuthService auth;

  @override
  State<CreateHouseholdDialog> createState() => _CreateHouseholdDialogState();
}

class _CreateHouseholdDialogState extends State<CreateHouseholdDialog> {
  final _nameController = TextEditingController();
  bool _working = false;
  String? _nameError;
  String? _formError;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Geef het huishouden een naam.');
      return;
    }

    setState(() {
      _formError = null;
      _working = true;
    });
    try {
      await widget.auth.createHousehold(name);
      if (!mounted) return;
      // Succes: sluit, bevestiging komt van de roepende pagina.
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
      title: const Text('Nieuw huishouden aanmaken'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Je wordt er direct OWNER van en wisselt meteen naar over — '
            'koken, plannen en boodschappen delen begint hier.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          AppTextField(
            controller: _nameController,
            label: 'Naam van het huishouden',
            icon: Icons.home_outlined,
            hint: 'bijv. Het huishouden van de familie…',
            error: _nameError,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            onChanged: (value) {
              if (_nameError != null) setState(() => _nameError = null);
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
              : const Icon(Icons.add_home_outlined),
          label: const Text('Aanmaken'),
        ),
      ],
    );
  }
}
