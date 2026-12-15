import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_card.dart';
import 'package:frontend/features/settings/models/storage_location.dart';

/// Een opslaglocatie in de lijst: type-icoon + naam +
/// fysieke-locatie/label, met bewerken-/verwijderen-knoppen.
///
/// De acties (dialogen, API-calls, 409-opruiming bij een niet-lege
/// locatie) blijven op de [StorageLocationsPage] via de callbacks.
class StorageLocationCard extends StatelessWidget {
  const StorageLocationCard({
    super.key,
    required this.location,
    required this.onEdit,
    required this.onDelete,
  });

  /// De opslaglocatie (API.md §6: naam, type, fysieke locatie).
  final StorageLocation location;

  /// Geroepen op "Bewerken".
  final VoidCallback onEdit;

  /// Geroepen op "Verwijderen" (de pagina vraagt zelf om bevestiging).
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: theme.colorScheme.primaryContainer,
            child: Icon(
              location.type.icon,
              size: 20,
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  location.name,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  '${location.physicalLocation} · ${location.type.label}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Bewerken',
            icon: const Icon(Icons.edit_outlined, size: 20),
            onPressed: onEdit,
          ),
          IconButton(
            tooltip: 'Verwijderen',
            icon: const Icon(Icons.delete_outline, size: 20),
            color: theme.colorScheme.error,
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}
