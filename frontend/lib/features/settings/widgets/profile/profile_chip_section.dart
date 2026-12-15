import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_chip_row.dart';
import 'package:frontend/core/widgets/app_section_header.dart';

/// Een "selectie van chip-ids" blokvorm in het profielscherm: een
/// [AppSectionHeader], daaronder de geselecteerde [AppChipRow] (of een
/// "geen"-melding) en een beheer-knop die de bijbehorende picker opent.
///
/// Dit is de **één** bouwsteen voor beide profiel-selecties — "Allergieën"
/// (chips met [AllergenIcon]-avatar) en "Te vermijden producten" (chips
/// zonder avatar) — zodat de twee blokken uniform ogen en dezelfde code
/// delen. De werkelijke picker- + diff-logica blijft op de [ProfilePage];
/// deze widget toont alleen de chips en geeft acties terug via callbacks.
class ProfileChipSection extends StatelessWidget {
  const ProfileChipSection({
    super.key,
    required this.title,
    required this.icon,
    required this.subtitle,
    required this.items,
    required this.names,
    this.avatars,
    required this.emptyText,
    required this.manageLabel,
    required this.manageIcon,
    required this.onRemoved,
    required this.onManage,
  });

  /// Sectietitel (bv. "Allergieën" of "Te vermijden producten").
  final String title;

  /// Gekleurd icoon vóór de titel.
  final IconData icon;

  /// Uitleg onder de titel.
  final String subtitle;

  /// De geselecteerde ids (volgorde = volgorde in het profiel).
  final List<String> items;

  /// id → toonbare naam (onbekende ids tonen de id zelf).
  final Map<String, String> names;

  /// id → avatar-widget vóór het label (bv. [AllergenIcon]); `null` =
  /// géén avatars (producten hebben géén emoji).
  final Map<String, Widget?>? avatars;

  /// Melding als [items] leeg is (bv. "Geen allergenen geregistreerd.").
  final String emptyText;

  /// Label van de beheer-knop (bv. "Allergenen beheren").
  final String manageLabel;

  /// Icoon van de beheer-knop.
  final IconData manageIcon;

  /// Geroepen met het id van de verwijderde chip.
  final ValueChanged<String> onRemoved;

  /// Geroepen op de beheer-knop → de bijbehorende picker openen.
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: title,
          icon: icon,
          subtitle: subtitle,
        ),
        const SizedBox(height: 12),
        AppChipRow(
          items: {for (final id in items) id: names[id] ?? id},
          avatars: avatars,
          emptyText: emptyText,
          onRemoved: onRemoved,
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: onManage,
          icon: Icon(manageIcon),
          label: Text(manageLabel),
        ),
      ],
    );
  }
}
