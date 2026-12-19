import 'package:flutter/material.dart';

/// Interactieve sterrenrij (1..[maxValue]) — de app-brede eenheid voor
/// "geef een waardering" (recept-rating, maaltijd-rating, …).
///
/// [value] = de huidige waardering (`0` = nog niet gekozen). Tappable
/// zolang [onChanged] is meegegeven én [enabled] is; elke ster zet de
/// waardering op diens eigen waarde (klassiek 1–5-sterren-gedrag).
class StarRatingRow extends StatelessWidget {
  const StarRatingRow({
    super.key,
    required this.value,
    this.onChanged,
    this.size = 32,
    this.filledColor = Colors.amber,
    this.maxValue = 5,
    this.enabled = true,
  });

  /// Huidige waardering; `0` = nog geen sterren gevuld.
  final int value;

  /// Kiescallback; `null` = read-only weergave.
  final ValueChanged<int>? onChanged;

  /// Grootte van elke ster-icoon.
  final double size;

  /// Kleur van de gevulde sterren (standaard amber; bv.
  /// `theme.colorScheme.primary` voor de recept-afleiding).
  final Color filledColor;

  /// Aantal sterren (standaard 5 = het rating-contract).
  final int maxValue;

  /// `false` = sterren niet tappable (bv. tijdens opslaan).
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= maxValue; i++)
          IconButton(
            // Alleen tappable rijen krijgen `star-N`-keys (de read-only
            // display-rijen blijven key-vrij zodat ze niet met elkaar
            // of met een editbare rij op hetzelfde scherm collidéren).
            key: onChanged != null ? ValueKey('star-$i') : null,
            tooltip: '$i ster${i == 1 ? '' : 'ren'}',
            padding: const EdgeInsets.symmetric(horizontal: 2),
            iconSize: size,
            icon: Icon(
              i <= value ? Icons.star : Icons.star_border,
              color: i <= value ? filledColor : theme.colorScheme.outline,
            ),
            onPressed: enabled && onChanged != null ? () => onChanged!(i) : null,
          ),
      ],
    );
  }
}
