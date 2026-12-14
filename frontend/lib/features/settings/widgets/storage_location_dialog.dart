import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/settings/models/storage_location.dart';
import 'package:frontend/features/settings/services/storage_location_service.dart';

/// Opslaglocatie-formulier (API.md §6 stock-service): **naam** (verplicht)
/// + **type** (ijskast / diepvriezer / kast / ander).
/// `location == null` = nieuwe locatie aanmaken (`POST /stock/locations`);
/// anders wijzigen (`PATCH /stock/locations/{id}`, alleen meegegeven
/// velden). API-fouten (bv. `400`) verschijnen in de dialoog.
class StorageLocationDialog extends StatefulWidget {
  const StorageLocationDialog({
    super.key,
    required this.service,
    this.location,
  });

  /// De `POST`/`PATCH`-calls (API.md §6 opslaglocaties).
  final StorageLocationService service;

  /// `null` = nieuwe locatie; anders de te wijzigen locatie.
  final StorageLocation? location;

  @override
  State<StorageLocationDialog> createState() => _StorageLocationDialogState();
}

class _StorageLocationDialogState extends State<StorageLocationDialog> {
  bool get _isEdit => widget.location != null;

  late final TextEditingController _name =
      TextEditingController(text: widget.location?.name ?? '');

  late final TextEditingController _location =
      TextEditingController(text: widget.location?.physicalLocation ?? '');

  late StorageLocationType _type = widget.location?.type ?? StorageLocationType.ijskast;

  bool _working = false;
  String? _nameError;
  String? _locationError;
  String? _formError;

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    final location = _location.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Geef het toestel een naam.');
      return;
    }
    if (location.isEmpty) {
      setState(() => _locationError = 'Geef de fysieke locatie (ruimte) op.');
      return;
    }

    setState(() {
      _formError = null;
      _working = true;
    });
    try {
      if (_isEdit) {
        await widget.service.update(
          widget.location!.id,
          name: name,
          type: _type,
          physicalLocation: location,
        );
      } else {
        await widget.service.create(
            name: name, type: _type, physicalLocation: location);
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
      title: Text(_isEdit
          ? 'Opslaglocatie wijzigen'
          : 'Opslaglocatie toevoegen'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _isEdit
                ? 'Naam, ruimte en type van "${widget.location!.name}" bijwerken.'
                : 'Geef het toestel een naam en de ruimte waarin het staat. '
                    'Bijv. "koelkast" in "keuken".',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          AppTextField(
            controller: _name,
            label: 'Naam',
            icon: Icons.device_thermostat,
            hint: 'bijv. koelkast',
            error: _nameError,
            onChanged: (value) {
              if (_nameError != null) setState(() => _nameError = null);
            },
          ),
          const SizedBox(height: 16),
          AppTextField(
            controller: _location,
            label: 'Fysieke locatie',
            icon: Icons.place_outlined,
            hint: 'bijv. keuken, gang, bijkeuken',
            error: _locationError,
            onChanged: (value) {
              if (_locationError != null) setState(() => _locationError = null);
            },
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Icon(Icons.category_outlined,
                  size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                'Type',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final type in StorageLocationType.values)
                ChoiceChip(
                  label: Text(type.label),
                  avatar: Icon(type.icon, size: 18),
                  selected: _type == type,
                  onSelected: _working
                      ? null
                      : (selected) {
                          if (selected) setState(() => _type = type);
                        },
                ),
            ],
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
