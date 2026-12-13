import 'package:flutter/material.dart';

/// Allergeen-pictogram (EU-14 masterlist, API.md §4): een herkenbaar emoji
/// per allergen-slug, zodat chips en kieslijst op afstand te lezen zijn
/// zonder de tekst. Onbekende slugs krijgen het neutrale
/// [Icons.health_and_safety]-fallback-icoon.
///
/// Slugs = de `id`-waarden uit `AllergenCatalog` (recipe-service, de enige
/// bron voor de seed). Een nieuw allergeen in de seed krijgt hier
/// automatisch géén emoji (fallback) tot het expliciet wordt toegevoegd.
class AllergenIcon extends StatelessWidget {
  const AllergenIcon({super.key, required this.slug, this.size = 16});

  /// Het allergen — de **masterlist-slug** (API v0.1.14: allergenen zijn
  /// alleen nog masterlist-ids, er bestaan géén "eigen allergieën").
  final String slug;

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

  /// Emoji voor deze slug, of `null` als het géén EU-14-slug is
  /// ([build] tekent dan de fallback).
  static String? emojiFor(String slug) => _emojiBySlug[slug];

  @override
  Widget build(BuildContext context) {
    final emoji = _emojiBySlug[slug];
    if (emoji != null) {
      return Text(
        emoji,
        style: TextStyle(fontSize: size * 1.4, height: 1),
      );
    }
    return Icon(Icons.health_and_safety, size: size);
  }
}
