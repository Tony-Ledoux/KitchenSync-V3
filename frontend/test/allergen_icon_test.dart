// AllergenIcon: pictogram per EU-14-slug (bron: `AllergenCatalog` in de
// recipe-service — dezelfde slugs als de seed, API.md §4) + fallback-icoon
// voor onbekende slugs. (API v0.1.14: allergenen zijn masterlist-ids;
// "eigen allergieën" bestaan niet meer.)
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend/features/settings/widgets/allergen_icon.dart';

/// De 14 slugs uit `AllergenCatalog.EU14` (zelfde volgorde).
const List<String> _eu14 = [
  'gluten',
  'kreeftachtigen',
  'eieren',
  'vis',
  'pinda',
  'soja',
  'melk',
  'noten',
  'selderij',
  'mosterd',
  'sesam',
  'sulfiet',
  'lupine',
  'schelpdieren',
];

void main() {
  test('Elke EU-14-slug heeft een emoji', () {
    for (final slug in _eu14) {
      expect(
        AllergenIcon.emojiFor(slug),
        isNotNull,
        reason: 'slug "$slug" mist een emoji',
      );
    }
  });

  test('Onbekende slug → geen emoji (fallback)', () {
    expect(AllergenIcon.emojiFor('ei'), isNull);
  });

  testWidgets('Tekent emoji voor masterlist-slug, icoon voor onbekende slug',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              AllergenIcon(slug: 'gluten'),
              AllergenIcon(slug: 'lactose-intolerantie'),
            ],
          ),
        ),
      ),
    );

    // Gluten = 🌾; onbekende slug = het neutrale health_and_safety-icoon.
    expect(find.text('🌾'), findsOneWidget);
    expect(find.byIcon(Icons.health_and_safety), findsOneWidget);
  });
}
