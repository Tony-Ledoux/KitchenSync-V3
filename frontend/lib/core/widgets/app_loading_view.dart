import 'package:flutter/material.dart';

/// Herbruikbare laad-indicator: een gecentreerde spinner met optionele
/// uitleg eronder (bv. "Wordt geladen…").
///
/// Vervangt de herhaalde `Center(child: CircularProgressIndicator())`-blokken
/// in alle lading-states van de pagina's.
class AppLoadingView extends StatelessWidget {
  const AppLoadingView({super.key, this.message});

  /// Optionele uitleg onder de spinner; `null` = alleen de spinner.
  final String? message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // De content (spinner + eventuele tekst) staat in een [FittedBox] die
    // zich aanpast aan de beschikbare ruimte in plaats van te overlopen —
    // bv. tijdens de bottom-sheet-ingangsanimatie is de toegewezen hoogte
    // kortstondig kleiner dan de spinner (standaard 36px). Zonder deze
    // FittedBox zou de [Column] (die haar kinderen onbeperkte ruimte
    // geeft) in zulke krappe momenten 2px overlopen.
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CircularProgressIndicator(strokeWidth: 3),
        if (message != null) ...[
          const SizedBox(height: 12),
          Text(
            message!,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ],
      ],
    );
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: FittedBox(
          fit: BoxFit.contain,
          child: content,
        ),
      ),
    );
  }
}
