// AllergenIcon: pictogram per EU-14-slug (bron: `AllergenCatalog` in de
// recipe-service — dezelfde slugs als de seed, API.md §4) + fallback-icoon
// voor eigen allergieën / onbekende slugs.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frontend/features/auth/models/user.dart';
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
        AllergenIcon.emojiFor(Allergen(allergenId: slug)),
        isNotNull,
        reason: 'slug "$slug" mist een emoji',
      );
    }
  });

  test('Eigen allergie (customText) → geen emoji (fallback)', () {
    expect(
      AllergenIcon.emojiFor(const Allergen(customText: 'Lactose-intolerantie')),
      isNull,
    );
  });

  test('Onbekende slug → geen emoji (fallback)', () {
    expect(AllergenIcon.emojiFor(Allergen(allergenId: 'ei')), isNull);
  });

  testWidgets('Tekent emoji voor masterlist-slug, icoon voor eigen allergie',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              AllergenIcon(allergen: const Allergen(allergenId: 'gluten')),
              AllergenIcon(allergen: const Allergen(customText: 'Lactose')),
            ],
          ),
        ),
      ),
    );

    // Gluten = 🌾; eigen allergie = het neutrale health_and_safety-icoon.
    expect(find.text('🌾'), findsOneWidget);
    expect(find.byIcon(Icons.health_and_safety), findsOneWidget);
  });
}
