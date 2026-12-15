import 'package:flutter/material.dart';

/// Herbruikbare sectiekop: een gekleurd icoon + titel, met een optionele
/// uitleg-subtitle eronder.
///
/// Dit vervangt het in profiel, kindprofielen en instellingen herhaalde
/// "Row(icon + title) + Padding(subtitle)"-patroon, zodat alle secties
/// (Allergieën, Te vermijden producten, Account, …) uniform beginnen.
class AppSectionHeader extends StatelessWidget {
  const AppSectionHeader({
    super.key,
    required this.title,
    this.icon,
    this.subtitle,
    this.danger = false,
  });

  /// Hoofdtekst van de sectie (bv. "Allergieën").
  final String title;

  /// Gekleurd icoon vóór de titel; `null` = alleen tekst.
  final IconData? icon;

  /// Uitleg onder de titel; `null` = geen uitleg.
  final String? subtitle;

  /// `true` = de kop wordt in de **foutkleur** getekend (destructieve
  /// secties, bv. "Account" met "Account verwijderen").
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = danger ? theme.colorScheme.error : theme.colorScheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: accent),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 26),
            child: Text(
              subtitle!,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
        ],
      ],
    );
  }
}
