import 'package:flutter/material.dart';

import 'package:frontend/features/auth/models/user.dart';

/// Allergeen-pictogram (EU-14 masterlist, API.md §4): een herkenbaar emoji
/// per allergen-slug, zodat chips en kieslijst op afstand te lezen zijn
/// zonder de tekst. Eigen allergieën (`customText`) en onbekende slugs
/// krijgen het neutrale [Icons.health_and_safety]-fallback-icoon.
///
/// Slugs = de `id`-waarden uit `AllergenCatalog` (recipe-service, de enige
/// bron voor de seed). Een nieuw allergeen in de seed krijgt hier
/// automatisch géén emoji (fallback) tot het expliciet wordt toegevoegd.
class AllergenIcon extends StatelessWidget {
  const AllergenIcon({super.key, required this.allergen, this.size = 16});

  /// Het allergene (masterlist-slug of eigen allergie).
  final Allergen allergen;

  /// Basistype; het emoji wordt iets groter getekend (~1.4×) zodat het
  /// optisch in dezelfde grootte blijft als een Material-icoon op [size].
  final double size;

  /// Emoji per slug (volgorde = `AllergenCatalog.EU14`).
  static const Map<String, String> _emojiBySlug = {
    'gluten': '🌾',
    'kreeftachtigen': '🦐',
    'eieren': '🥚',
    'vis': '🐟',
    'pinda': '🥜',
    'soja': '🌱',
    'melk': '🥛',
    'noten': '🌰',
    'selderij': '🥬',
    'mosterd': '🫙',
    'sesam': '🥯',
    'sulfiet': '🍷',
    'lupine': '💜',
    'schelpdieren': '🦪',
  };

  /// Emoji voor dit allergene, of `null` als het géén EU-14-slug is
  /// (eigen allergie of onbekende slug → [build] tekent de fallback).
  static String? emojiFor(Allergen a) => _emojiBySlug[a.allergenId];

  @override
  Widget build(BuildContext context) {
    final emoji = _emojiBySlug[allergen.allergenId];
    if (emoji != null) {
      return Text(
        emoji,
        style: TextStyle(fontSize: size * 1.4, height: 1),
      );
    }
    return Icon(Icons.health_and_safety, size: size);
  }
}
