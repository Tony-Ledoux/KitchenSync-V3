import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_card.dart';
import 'package:frontend/features/settings/models/invitation.dart';

/// Een openstaande uitnodiging: e-mailadres + vervaldatum, met een
/// "intrekken"-knop. De intrekkings-actie (API-call + herladen) blijft
/// op de [MembersPage] via [onRevoke].
class InvitationCard extends StatelessWidget {
  const InvitationCard({
    super.key,
    required this.invitation,
    required this.onRevoke,
  });

  /// De openstaande uitnodiging (API.md §3: e-mail, TTL 72 h).
  final Invitation invitation;

  /// Geroepen op "Intrekken".
  final VoidCallback onRevoke;

  /// ISO-timestamp (`2026-12-13T10:00:00Z`) → `dd/mm/jjjj`;
  /// onherkenbaar = ongewijzigd tonen.
  String _formatDate(String iso) {
    final date = DateTime.tryParse(iso);
    if (date == null) return iso;
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Icon(Icons.mark_email_read_outlined, color: theme.colorScheme.outline),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  invitation.email,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (invitation.expiresAt != null)
                  Text(
                    'verloopt ${_formatDate(invitation.expiresAt!)}',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.outline),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Intrekken',
            icon: const Icon(Icons.block, size: 20),
            color: theme.colorScheme.error,
            onPressed: onRevoke,
          ),
        ],
      ),
    );
  }
}
