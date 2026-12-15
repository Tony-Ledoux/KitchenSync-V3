import 'package:flutter/material.dart';

/// Herbruikbare bevestigingsdialoog (Annuleren + een actieknop, optioneel
/// in de foutkleur voor destructieve acties).
///
/// Vervangt de zes herhaalde `AlertDialog`-blokken voor "Uitloggen?",
/// "Account verwijderen?", "Huishouden verwijderen?", "Kind verwijderen?",
/// lid verwijderen en opslaglocatie verwijderen — allemaal dezelfde vorm
/// (titel, melding, cancel, confirm).
///
/// Gebruik via [show]:
/// ```dart
/// final ok = await AppConfirmDialog.show(context,
///     title: 'Kind verwijderen?',
///     message: '"Jan" wordt uit het huishouden verwijderd.',
///     confirmLabel: 'Verwijderen',
///     danger: true);
/// if (ok) { … }
/// ```
class AppConfirmDialog extends StatelessWidget {
  const AppConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    this.confirmLabel = 'Bevestigen',
    this.cancelLabel = 'Annuleren',
    this.danger = false,
  });

  /// Vraag of de gebruiker bevestigde — `true` op de actieknop, `false` op
  /// annuleren (of sluiten via backdrop/ESC).
  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Bevestigen',
    String cancelLabel = 'Annuleren',
    bool danger = false,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AppConfirmDialog(
        title: title,
        message: message,
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
        danger: danger,
      ),
    );
    return result ?? false;
  }

  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          style: danger
              ? FilledButton.styleFrom(
                  backgroundColor: theme.colorScheme.error,
                  foregroundColor: theme.colorScheme.onError,
                )
              : null,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    );
  }
}
