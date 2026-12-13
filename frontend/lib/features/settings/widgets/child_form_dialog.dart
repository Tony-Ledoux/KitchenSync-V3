import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/settings/models/child_profile.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/services/household_service.dart';
import 'package:frontend/features/settings/widgets/allergen_icon.dart';
import 'package:frontend/features/settings/widgets/allergen_picker_dialog.dart';

/// Dialoog voor één kindprofiel (API.md §3): **naam** (verplicht),
/// **geboortedatum** (optioneel, datepicker) en **allergenen** (chips +
/// de masterlist-kieslijst). `child == null` = nieuw kind aanmaken
/// (`POST …/children`); anders wijzigen (`PATCH …/children/{id}`, alleen
/// meegegeven velden — contract "alleen opgegeven velden worden
/// gewijzigd").
class ChildFormDialog extends StatefulWidget {
  const ChildFormDialog({
    super.key,
    required this.service,
    required this.allergens,
    required this.householdId,
    this.child,
  });

  /// De `POST`/`PATCH`-calls (API.md §3 kindprofielen).
  final HouseholdService service;

  /// Bron van de allergen-masterlist (chip-namen + kiesdialoog).
  final AllergenMasterService allergens;

  /// Het huishouden waar het profiel bij hoort (actief huishouden).
  final String householdId;

  /// `null` = nieuw kind; anders het te wijzigen profiel.
  final ChildProfile? child;

  @override
  State<ChildFormDialog> createState() => _ChildFormDialogState();
}

class _ChildFormDialogState extends State<ChildFormDialog> {
  bool get _isEdit => widget.child != null;

  late final TextEditingController _name =
      TextEditingController(text: widget.child?.name ?? '');
  late final TextEditingController _birthDateCtrl =
      TextEditingController(text: _initialBirthDateText());

  /// Geboortedatum; ISO `YYYY-MM-DD` (API.md §3); `null` = niet opgegeven.
  DateTime? _birthDate;

  /// Werkselectie allergenen (masterlist-ids).
  late List<String> _allergens =
      List.of(widget.child?.allergens ?? const <String>[]);

  /// Chip-namen (`id` → `name` uit de masterlist); onbekende ids tonen
  /// de slug zelf (zelfde fallback als de profielpagina).
  Map<String, String> _allergenNames = const {};

  bool _working = false;
  String? _nameError;
  String? _formError;

  @override
  void initState() {
    super.initState();
    _birthDate = DateTime.tryParse(widget.child?.birthDate ?? '');
    _loadAllergenNames();
  }

  @override
  void dispose() {
    _name.dispose();
    _birthDateCtrl.dispose();
    super.dispose();
  }

  /// Masterlist laden voor de **chip-namen** (id → menselijke naam).
  /// Best-effort: bij een laadfout tonen de chips de slug zelf.
  Future<void> _loadAllergenNames() async {
    try {
      final list = await widget.allergens.listAllergens();
      if (!mounted) return;
      setState(() {
        _allergenNames = {for (final a in list) a.id: a.name};
      });
    } catch (_) {
      // negeren: fallback = de slug.
    }
  }

  /// `dd/mm/jjjj` (leeg bij `null`) — toonvorm in het veld; de server
  /// spreekt ISO (zie [_birthDateIso]).
  String _initialBirthDateText() {
    final d = _birthDate;
    return d == null ? '' : _formatDate(d);
  }

  String _formatDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/${d.year}';

  /// `YYYY-MM-DD` — **niet** `toIso8601String()` (die levert een full
  /// datetime op die de server afwijst; hetzelfde als de profielpagina).
  String? get _birthDateIso {
    final d = _birthDate;
    if (d == null) return null;
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? now,
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: 'Kies de geboortedatum',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _birthDate = picked;
      _birthDateCtrl.text = _formatDate(picked);
    });
  }

  void _removeAllergen(String id) {
    setState(() {
      _allergens.removeWhere((a) => a == id);
    });
  }

  Future<void> _openPicker() async {
    // De kiesdialoog (bottom sheet) retourneert de **volledige nieuwe
    // selectie** (toogled); `null` = "Annuleren" → niets doen.
    final selection = await showModalBottomSheet<List<String>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (dialogContext) => AllergenPickerDialog(
        service: widget.allergens,
        selected: _allergens,
      ),
    );
    if (selection == null || !mounted) return;
    setState(() {
      _allergens = List.of(selection);
    });
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Geef het kind een naam.');
      return;
    }

    setState(() {
      _formError = null;
      _working = true;
    });
    try {
      if (_isEdit) {
        await widget.service.updateChild(
          widget.householdId,
          widget.child!.childId,
          name: name,
          birthDate: _birthDateIso,
          allergens: List.of(_allergens),
        );
      } else {
        await widget.service.createChild(
          widget.householdId,
          name: name,
          birthDate: _birthDateIso,
          allergens: List.of(_allergens),
        );
      }
      if (!mounted) return;
      // Sluit; de roepende pagina ververs de lijst en toont de bevestiging.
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
      title: Text(_isEdit ? 'Kind bewerken' : 'Kind toevoegen'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _isEdit
                ? 'Naam, geboortedatum en allergenen van '
                    '${widget.child!.name} bijwerken.'
                : 'Een profiel zonder account — aanwezigheid en allergenen '
                    'voor recepten en waarschuwingen.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          AppTextField(
            controller: _name,
            label: 'Naam',
            icon: Icons.child_care_outlined,
            hint: 'bijv. Jan',
            error: _nameError,
            textInputAction: TextInputAction.next,
            onChanged: (value) {
              if (_nameError != null) setState(() => _nameError = null);
            },
          ),
          const SizedBox(height: 16),
          AppTextField(
            controller: _birthDateCtrl,
            label: 'Geboortedatum',
            icon: Icons.cake_outlined,
            readOnly: true,
            hint: 'dd/mm/jjjj',
            helper: 'Optioneel',
            onTap: _working ? null : _pickBirthDate,
          ),
          const SizedBox(height: 16),
          // Allergieën: chips (verwijderbaar) + de masterlist-kieslijst.
          Row(
            children: [
              Icon(Icons.health_and_safety,
                  size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                'Allergieën',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          if (_allergens.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final id in _allergens)
                  Chip(
                    label: Text(_allergenNames[id] ?? id),
                    avatar: AllergenIcon(slug: id),
                    onDeleted: () => _removeAllergen(id),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _working ? null : _openPicker,
              icon: const Icon(Icons.tune, size: 18),
              label: const Text('Allergenen beheren'),
            ),
          ),
          if (_formError != null) ...[
            const SizedBox(height: 8),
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
              : Icon(_isEdit ? Icons.save_outlined : Icons.add),
          label: Text(_isEdit ? 'Bewaren' : 'Toevoegen'),
        ),
      ],
    );
  }
}
