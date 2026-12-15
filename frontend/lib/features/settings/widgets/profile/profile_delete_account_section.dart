import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_confirm_dialog.dart';
import 'package:frontend/core/widgets/app_section_header.dart';

/// Destructieve "Account"-sectie onderaan het profielscherm: uitleg + een
/// rode "Account verwijderen"-knop (met loading-state).
///
/// De bevestigingsdialoog ([AppConfirmDialog]) hoort bij de UI en zit dus
/// hier; de daadwerkelijke `DELETE /auth/account` + sessie-afhandeling
/// (tokens wissen, terug naar login) blijft op de [ProfilePage] en wordt
/// geroepen via [onDelete] na bevestiging.
class ProfileDeleteAccountSection extends StatelessWidget {
  const ProfileDeleteAccountSection({
    super.key,
    required this.deleting,
    required this.onDelete,
  });

  /// `true` = de verwijdering is onderweg (knop toont een spinner).
  final bool deleting;

  /// Geroepen **na** de bevestiging → de [ProfilePage] doet de API-call.
  final VoidCallback onDelete;

  /// Bevestigingsdialoog vóór de destructieve actie; `true` = bevestigd.
  Future<bool> _confirm(BuildContext context) {
    return AppConfirmDialog.show(
      context,
      title: 'Account verwijderen?',
      message:
          'Je account wordt definitief verwijderd: je bent op alle '
          'apparaten uitgelogd en je deelnames aan huishoudens worden '
          'beëindigd. Huishoudens waarvan je het enige lid bent, worden '
          'samen met hun data (lijsten, kindprofielen, foto’s) '
          'verwijderd. Dit kan niet ongedaan worden gemaakt.\n\n'
          'Bent je eigenaar van een huishouden met andere leden? Draai dan '
          'eerst het eigenaarschap over, anders mislukt de verwijdering.',
      confirmLabel: 'Account verwijderen',
      danger: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: 'Account',
          icon: Icons.delete_forever_outlined,
          danger: true,
          subtitle:
              'Account verwijderen beëindigt alle huishouden-deelnames, '
              'verwijdert huishoudens waarvan je het enige lid bent, en '
              'logt je op alle apparaten uit. Eigendoms overdragen bij '
              'huishoudens met andere leden gaat eerst.',
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: theme.colorScheme.error,
            side: BorderSide(color: theme.colorScheme.error),
          ),
          onPressed: deleting
              ? null
              : () async {
                  if (await _confirm(context)) onDelete();
                },
          icon: deleting
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.delete_outline),
          label: Text(deleting ? 'Wordt verwijderd…' : 'Account verwijderen'),
        ),
      ],
    );
  }
}
