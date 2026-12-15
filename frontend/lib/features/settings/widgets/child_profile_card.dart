import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_card.dart';
import 'package:frontend/core/widgets/app_chip_row.dart';
import 'package:frontend/features/settings/models/child_profile.dart';
import 'package:frontend/features/settings/widgets/allergen_icon.dart';

/// Een kindprofiel in de lijst (API.md §3): initial-letter-avatar + naam +
/// geboortedatum + **allergen-chips** + **te-venijden-product-chips**, met
/// bewerken-/verwijderen-knoppen.
///
/// De pagina bezit de acties (formulier, bevestiging, API-calls); deze
/// widget toont alleen de data en geeft de acties terug via [onEdit]/
/// [onDelete]. De kaart-stijl komt uit [AppCard] (app-uniform, radius 16).
class ChildProfileCard extends StatelessWidget {
  const ChildProfileCard({
    super.key,
    required this.child,
    required this.allergenNames,
    required this.avoidProductNames,
    required this.onEdit,
    required this.onDelete,
  });

  /// Het kindprofiel (API.md §3: naam, geboortedatum, allergenen,
  /// te-venijden-producten).
  final ChildProfile child;

  /// Allergen-chip-namen (`id` → `name` uit de masterlist); onbekende
  /// ids tonen de slug zelf.
  final Map<String, String> allergenNames;

  /// Te-venijden-product-chip-namen (`id` → `name` uit de catalogus);
  /// onbekende ids tonen de id zelf.
  final Map<String, String> avoidProductNames;

  /// Geroepen op "Bewerken".
  final VoidCallback onEdit;

  /// Geroepen op "Verwijderen" (de pagina vraagt zelf om bevestiging).
  final VoidCallback onDelete;

  /// `YYYY-MM-DD` (API) → `dd/mm/jjjj` (toon); onherkenbaar = ongewijzigd.
  String _formatBirthDate(String iso) {
    final parts = iso.split('-');
    if (parts.length != 3) return iso;
    return '${parts[2]}/${parts[1]}/${parts[0]}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Text(
                  child.name.isNotEmpty ? child.name[0].toUpperCase() : '?',
                  style: TextStyle(
                    color: theme.colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      child.name,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    if (child.birthDate != null)
                      Text(
                        'Geb. ${_formatBirthDate(child.birthDate!)}',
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
          if (child.allergens.isNotEmpty) ...[
            const SizedBox(height: 8),
            AppChipRow(
              items: {
                for (final id in child.allergens)
                  id: allergenNames[id] ?? id
              },
              avatars: {
                for (final id in child.allergens) id: AllergenIcon(slug: id)
              },
            ),
          ],
          if (child.avoidProducts.isNotEmpty) ...[
            const SizedBox(height: 8),
            AppChipRow(
              items: {
                for (final id in child.avoidProducts)
                  id: avoidProductNames[id] ?? id
              },
            ),
          ],
        ],
      ),
    );
  }
}
