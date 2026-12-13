import 'package:flutter/material.dart';

/// KitchenSync-logo (assets/images/login_hero.png, transparante achtergrond):
/// koken + maaltijden plannen + boodschappen, één embleem — plus het app-naam.
///
/// Hergebruikbare header: centraal op het loginscherm, maar ook bruikbaar
/// op andere schermen (instellingen, empty states) via [size] en [showName].
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 96, this.showName = true});

  /// Afmetingen (breedte = hoogte) van het logo-embleem.
  final double size;

  /// Toon ook de app-naam ("KitchenSync") onder het logo.
  final bool showName;

  @override
  Widget build(BuildContext context) {
    // FittedBox(scaleDown): op smalle viewports (kleine apparaten, tests
    // met de ruime test-font) schaalt het blok in plaats van dat de Row
    // overloopt; op brede schermen blijft alles op natuurformaat
    // (scaleDown schaalt nooit omhoog).
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: size,
            height: size,
            child: Image.asset(
              'assets/images/login_hero.png',
              fit: BoxFit.contain,
              filterQuality: FilterQuality.medium,
            ),
          ),
          if (showName) ...[
            const SizedBox(width: 16), // width i.p.v. height in een Row!
            Column(
              crossAxisAlignment: CrossAxisAlignment.start, // Lijnt beide teksten links uit
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'KitchenSync',
                  style: Theme.of(context).textTheme.headlineLarge
                      ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.5),
                ),
                const SizedBox(height: 4),
                Text(
                  'Alleen de afwas niet',
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w400, letterSpacing: 0.5),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
