import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_card.dart';
import 'package:frontend/features/planning/models/planning.dart';

/// Eén dag uit het weekoverzicht (API.md §5 `WeekDayDto`):
/// datum + (optioneel) 🎂-badge met de jarige(n) die dag, het geplande
/// hoofdgerecht en dessert, en wie die dag afwezig staat.
///
/// [profileNames] = profiel-id → naam (leden + kinderen), zodat de
/// jarige- en afwezigheids-badges leesbaar zijn; ontbrekende ids toont
/// de UI zelf (best-effort ophaling van de profielen).
class PlanningDayCard extends StatelessWidget {
  const PlanningDayCard({
    super.key,
    required this.day,
    this.profileNames = const {},
    this.onTap,
  });

  final WeekDay day;
  final Map<String, String> profileNames;
  final VoidCallback? onTap;

  String _name(String profileId) => profileNames[profileId] ?? profileId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final birthdayNames =
        [for (final id in day.birthday) _name(id)].join(', ');
    final absentNames = [for (final id in day.absent) _name(id)].join(', ');
    final dayLabel = formatDayName(day.date);

    final rows = <Widget>[
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              dayLabel,
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          if (day.birthday.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.cake_outlined,
                      size: 16, color: theme.colorScheme.onPrimaryContainer),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      birthdayNames,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
      const SizedBox(height: 8),
      _mealRow(context, theme, Icons.restaurant_menu, day.main),
      if (day.dessert != null) _mealRow(context, theme, Icons.icecream_outlined, day.dessert),
      if (day.birthday.isNotEmpty && day.birthdayAbsent)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              Icon(Icons.event_busy,
                  size: 16, color: theme.colorScheme.tertiary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'De jarige is die dag afwezig.',
                  style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.tertiary),
                ),
              ),
            ],
          ),
        ),
      if (day.absent.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              Icon(Icons.person_off_outlined,
                  size: 16, color: theme.colorScheme.outline),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Afwezig: $absentNames',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ),
            ],
          ),
        ),
    ];

    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: rows,
      ),
    );
  }

  Widget _mealRow(
      BuildContext context, ThemeData theme, IconData icon, Meal? meal) {
    final name = meal?.recipeSnapshotName ?? '—';
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          Icon(icon,
              size: 18,
              color: meal == null ? theme.colorScheme.outline : null),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: meal == null ? theme.colorScheme.outline : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
