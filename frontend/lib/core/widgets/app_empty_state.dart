import 'package:flutter/material.dart';

/// Herbruikbare leeg-état: een groot icoon + titel + optionele uitleg,
/// gecentreerd in de beschikbare ruimte.
///
/// Vervangt het in kindprofielen, leden, opslaglocaties en de home-stubs
/// herhaalde `Center(Padding(Column(icon, title, subtitle)))`-blok, zodat
/// alle lege lijsten op dezelfde manier ogen.
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
  });

  /// Het illustratieve icoon (bv. `Icons.child_care_outlined`).
  final IconData icon;

  /// De korte boodschap (bv. "Nog geen kindprofielen.").
  final String title;

  /// Optionele uitleg die de gebruider verder helpt.
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text(title, style: theme.textTheme.titleSmall),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
