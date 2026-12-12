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
    return Row(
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
          const SizedBox(height: 12),
          Text(
            'KitchenSync',
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.5),
          ),
        ],
      ],
    );
  }
}
