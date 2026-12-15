import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_empty_state.dart';

/// Herbruikbare "binnenkort"-pagina voor de nog-te-bouwen tabs
/// (Inventaris, Planning, Boodschappen — Recepten en Producten hebben
/// al een eigen feature-pagina).
///
/// Deliberate **stub**: géén feature-code (geen service/model), alleen
/// icoon + titel + uitleg — de core-bouwsteen [AppEmptyState], dus
/// precies dezelfde stijl als de andere lege states in de app.
/// Zodra de echte feature bestaat, vervangt die zijn stub in
/// `pages/stubs/` — de navigatie en de overige tabs blijven onaangetast.
class StubPage extends StatelessWidget {
  const StubPage({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  /// Het tab-icoon (bv. `Icons.inventory_2_outlined`).
  final IconData icon;

  /// De tab-titel (bv. "Inventaris").
  final String title;

  /// De "binnenkort"-uitleg.
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return AppEmptyState(
      icon: icon,
      title: title,
      subtitle: subtitle,
    );
  }
}
