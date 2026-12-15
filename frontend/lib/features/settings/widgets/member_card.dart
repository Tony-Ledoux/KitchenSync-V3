import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_card.dart';
import 'package:frontend/core/widgets/app_chip_row.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/settings/models/member.dart';
import 'package:frontend/features/settings/widgets/allergen_icon.dart';

/// Een lid in de ledenlijst: initial-letter-avatar + naam + e-mail +
/// rol-badge, met allergen-chips en — afhankelijk van de rolregels —
/// een verwijderen-/eigenaar-maken-knop.
///
/// De UI-regels (wie mag wat) worden door de [MembersPage] berekend en
/// als [canRemove]/[canMakeOwner] meegegeven; de werkelijke acties
/// (bevestiging, API-call) blijven op de pagina via de callbacks.
/// (API.md §2.3: de backend beslist, de UI toont.)
class MemberCard extends StatelessWidget {
  const MemberCard({
    super.key,
    required this.member,
    required this.isSelf,
    required this.canRemove,
    required this.canMakeOwner,
    required this.allergenNames,
    required this.onRemove,
    required this.onMakeOwner,
  });

  /// Het lid (API.md §3: naam, e-mail, rol, allergenen).
  final Member member;

  /// `true` als dit de ingelogde gebruiker is (badge "Jij · …").
  final bool isSelf;

  /// `true` = de "verwijderen/uit huis stappen"-knop tonen.
  final bool canRemove;

  /// `true` = de "eigenaar maken"-knop tonen.
  final bool canMakeOwner;

  /// Allergen-chip-namen (`id` → `name` uit de masterlist); onbekende
  /// ids tonen de slug zelf.
  final Map<String, String> allergenNames;

  /// Geroepen op "verwijderen"/"uit huis stappen" (bevestiging = pagina).
  final VoidCallback onRemove;

  /// Geroepen op "eigenaar maken" (bevestiging = pagina).
  final VoidCallback onMakeOwner;

  Widget _roleBadge(ThemeData theme) {
    final isOwner = member.role == HouseholdRole.owner;
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Chip(
        visualDensity: VisualDensity.compact,
        backgroundColor: isOwner
            ? theme.colorScheme.secondaryContainer
            : theme.colorScheme.surfaceContainerHighest,
        label: Text(isSelf ? 'Jij · ${member.role.label}' : member.role.label,
            style: TextStyle(
              color: isOwner
                  ? theme.colorScheme.onSecondaryContainer
                  : theme.colorScheme.onSurfaceVariant,
              fontSize: 12,
            )),
        avatar: isOwner
            ? Icon(Icons.gpp_bad,
                size: 14, color: theme.colorScheme.onSecondaryContainer)
            : null,
      ),
    );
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
                  member.displayName.isNotEmpty
                      ? member.displayName[0].toUpperCase()
                      : '?',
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
                      member.displayName,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (member.name != null &&
                        member.name!.trim() != member.email)
                      Text(
                        member.email,
                        style: theme.textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              _roleBadge(theme),
              if (canRemove)
                IconButton(
                  tooltip: isSelf ? 'Uit huis stappen' : 'Verwijderen',
                  icon: const Icon(Icons.person_remove, size: 20),
                  color: theme.colorScheme.error,
                  onPressed: onRemove,
                ),
              if (canMakeOwner)
                IconButton(
                  tooltip: 'Eigenaar maken',
                  icon: const Icon(Icons.gpp_bad, size: 20),
                  onPressed: onMakeOwner,
                ),
            ],
          ),
          if (member.allergens.isNotEmpty) ...[
            const SizedBox(height: 8),
            AppChipRow(
              items: {
                for (final id in member.allergens) id: allergenNames[id] ?? id
              },
              avatars: {
                for (final id in member.allergens) id: AllergenIcon(slug: id, size: 14)
              },
            ),
          ],
        ],
      ),
    );
  }
}
