import 'package:flutter/material.dart';

import 'error_box.dart';

/// Herbruikbare fout-état met retry-knop: een [ErrorBox] met daaronder een
/// "Opnieuw proberen"-knop (tonal).
///
/// Vervangt de in kindprofielen, leden, opslaglocaties en AI-instellingen
/// herhaalde `ErrorBox + FilledButton.tonal('Opnieuw proberen')`-combinatie.
class AppErrorRetry extends StatelessWidget {
  const AppErrorRetry({
    super.key,
    required this.message,
    required this.onRetry,
  });

  /// De foutmelding (Nederlandse API-melding, API.md §1.1).
  final String message;

  /// De herhalingsactie (meestal het opnieuw laden van de lijst).
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ErrorBox(message: message),
            const SizedBox(height: 12),
            FilledButton.tonal(onPressed: onRetry, child: const Text('Opnieuw proberen')),
          ],
        ),
      ),
    );
  }
}
