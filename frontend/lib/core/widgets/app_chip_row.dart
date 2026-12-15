import 'package:flutter/material.dart';

import 'app_chip.dart';

/// Herbruikbare rij van verwijderbare chips (allergenen, te-venijden-
/// producten, …): een [Wrap] van [AppChip] met optionele "geen"-melding.
///
/// Vervangt de in profiel én kindprofielen herhaalde `Wrap(children:
/// [Chip(label, avatar, onDeleted) …])`-blokken; de chip-stijl blijft één
/// keer gedefinieerd in [AppChip].
///
/// [items] is een kaart van id → naam (de toonbare tekst); [avatars]
/// is een kaart van id → avatar-widget (bv. [AllergenIcon]) en mag `null`
/// zijn (producten hebben géén emoji). [onRemoved] wordt geroepen met het
/// id van de verwijderde chip.
class AppChipRow extends StatelessWidget {
  const AppChipRow({
    super.key,
    required this.items,
    this.avatars,
    this.emptyText,
    this.onRemoved,
  });

  /// id → toonbare naam (volgorde = volgorde in het profiel).
  final Map<String, String> items;

  /// id → avatar-widget vóór het label; `null` = géén avatars.
  final Map<String, Widget?>? avatars;

  /// Melding als [items] leeg is; `null` = niets tonen.
  final String? emptyText;

  /// `null` = chips niet verwijdertbaar (alleen tonen).
  final ValueChanged<String>? onRemoved;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return Text(
        emptyText ?? '',
        style: Theme.of(context).textTheme.bodySmall,
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final entry in items.entries)
          AppChip(
            label: entry.value,
            avatar: avatars?[entry.key],
            onDeleted: onRemoved == null ? null : () => onRemoved!(entry.key),
          ),
      ],
    );
  }
}
