import 'package:flutter/material.dart';

/// Herbruikbare kaart: de app-brede eenheid "een blok content" (huishouden-
/// kaart, kindprofielkaart, sectie in instellingen, …).
///
/// De stijl is hier **één keer** gedefinieerd (surfaceContainerLow, radius,
/// elevation 0) zodat kaarten in home, settings, profielen en lijsten
/// uniform ogen — in plaats dat elke pagina zijn eigen `Card(…)`-configuratie
/// met subtiele verschillen heeft.
///
/// [onTap] (optioneel) maakt de hele kaart tikkbaar met de standaard-
/// ink-effecten; [padding]/[margin] worden doorgegeven aan de [Card].
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.onTap,
    this.radius = 16,
  });

  final Widget child;

  /// Interne padding om [child] (veel bestaande kaarten hebben expliciet
  /// `EdgeInsets.all(12)` — geef die door, anders niks).
  final EdgeInsetsGeometry? padding;

  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;

  /// Hoekstraal; `16` = app-standaard, `12` = de oude huishouden-kaarten.
  final double radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = Padding(
      padding: padding ?? EdgeInsets.zero,
      child: child,
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      margin: margin,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      child: onTap == null
          ? content
          : Material(
              color: Colors.transparent,
              child: InkWell(onTap: onTap, child: content),
            ),
    );
  }
}
