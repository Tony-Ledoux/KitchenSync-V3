import 'package:flutter/material.dart';

/// Herbruikbare **keyboard-aware bottom-sheet** frame voor formulieren.
///
/// Op Android verschuift het virtuele toetsenbord het scherm omhoog; een
/// gewone `AlertDialog` met velden **overloopt** dan (de sheet staat op een
/// vaste positie). Een bottom sheet die `viewInsets.bottom` als padding
/// onderaan meeneemt schuift wél mee, en met een scrollbare body + een
/// vaste actiebalk blijft alles bereikbaar. Dit is de basis voor
/// formulier-sheets (bv. het kindprofiel-formulier met allergenen én
/// te-venijden-producten) en is ook de reden dat pickers bottom sheets
/// zijn in plaats van dialogs.
///
/// Bouwstenen: kop (titel + subtitle), een scrollbare body ([child]), en
/// een **vaste** actiebalk ([actions]) onderaan. De totale hoogte is
/// afgeleid uit het zichtbare venster (venster − keyboard), dus nooit
/// groter dan het scherm, en de body scrolt als ze te lang is.
class AppFormSheet extends StatelessWidget {
  const AppFormSheet({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
    this.actions,
  });

  final String title;
  final String? subtitle;

  /// De formulierinhoud (velden, chips, …). Wordt in een scrollbare
  /// container geplaatst.
  final Widget child;

  /// Actiebalk (bv. Annuleren + Bewaren). Wordt **vaste** onderaan
  /// getoond en schuift mee met de keyboard.
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;
    // Max. hoogte = 85% van het venster (venster is reeds het scherm; met
    // een open keyboard is het venster kleiner → de sheet past zich aan).
    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(subtitle!, style: theme.textTheme.bodySmall),
                    ],
                  ],
                ),
              ),
            ),
            Flexible(
              fit: FlexFit.loose,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: child,
              ),
            ),
            if (actions != null)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  // `Wrap` i.p.v. `Row`: op een smal scherm (of met een
                  // open toetsenbord) wikkelen te-brede acties naar de
                  // volgende regel in plaats van te overflowen.
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: actions!,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
