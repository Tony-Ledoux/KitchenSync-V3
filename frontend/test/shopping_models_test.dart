import 'package:flutter_test/flutter_test.dart';

import 'package:frontend/features/shopping/models/shopping.dart';

/// Tests voor de boodschappen-modellen (API.md §5, v0.1.34):
/// `fromJson`-tolerantie (afwezige/verkeerde types → safe-defaults) en
/// de `quantityLabel`/`formatQuantity`-conventies (Nederlands komma-getal).
void main() {
  group('ShoppingItem', () {
    test('volledige payload wordt 1-op-1 geparse', () {
      final item = ShoppingItem.fromJson({
        'id': 'i1',
        'name': 'Kipfilet',
        'quantity': 500,
        'unit': 'gram',
        'checked': true,
        'checkedBy': 'p1',
        'addedBy': 'u1',
        'createdAt': '2026-12-18T10:00:00Z',
        'updatedAt': '2026-12-18T10:05:00Z',
      });
      expect(item.id, 'i1');
      expect(item.name, 'Kipfilet');
      expect(item.quantity, 500);
      expect(item.unit, 'gram');
      expect(item.checked, isTrue);
      expect(item.checkedBy, 'p1');
      expect(item.addedBy, 'u1');
      expect(item.createdAt, '2026-12-18T10:00:00Z');
      expect(item.quantityLabel, '500 gram');
    });

    test('afwezige optionele velden → null/false (simpel "1 stuks"-item)', () {
      final item = ShoppingItem.fromJson({'id': 'i2', 'name': 'Brood'});
      expect(item.quantity, isNull);
      expect(item.unit, isNull);
      expect(item.checked, isFalse);
      expect(item.checkedBy, isNull);
      expect(item.addedBy, isNull);
      expect(item.quantityLabel, isEmpty);
    });

    test('verkeerde types worden overgeslagen, niet gecrasht', () {
      final item = ShoppingItem.fromJson({
        'id': 'i3',
        'name': 'Melk',
        'quantity': 'veel', // geen num → null
        'unit': 42, // geen String → null
        'checked': 'ja', // geen bool → false
        'checkedBy': 7, // geen String → null
      });
      expect(item.quantity, isNull);
      expect(item.unit, isNull);
      expect(item.checked, isFalse);
      expect(item.checkedBy, isNull);
    });

    test('quantityLabel: decimaal aantal → Nederlands komma-getal', () {
      final item = ShoppingItem(
        id: 'i4',
        name: 'Room',
        quantity: 0.75,
        unit: 'liter',
      );
      expect(item.quantityLabel, '0,75 liter');
    });

    test('quantityLabel: eenheid leeg → geen label', () {
      final item = ShoppingItem(id: 'i5', name: 'X', quantity: 2, unit: '');
      expect(item.quantityLabel, isEmpty);
    });
  });

  group('MissingItemEntry', () {
    test('volledige payload (met avoidedBy)', () {
      final entry = MissingItemEntry.fromJson({
        'name': 'Kip',
        'quantity': 1,
        'unit': 'kg',
        'avoidedBy': ['p1', 'c1'],
      });
      expect(entry.name, 'Kip');
      expect(entry.quantity, 1);
      expect(entry.unit, 'kg');
      expect(entry.avoidedBy, ['p1', 'c1']);
      expect(entry.quantityLabel, '1 kg');
    });

    test('avoidedBy afwezig/ongeldig → leeg (niemand vermijdt)', () {
      expect(MissingItemEntry.fromJson({'name': 'X'}).avoidedBy, isEmpty);
      expect(
        MissingItemEntry.fromJson({'name': 'X', 'avoidedBy': 'p1'}).avoidedBy,
        isEmpty,
      );
      expect(
        MissingItemEntry.fromJson(
            {'name': 'X', 'avoidedBy': ['p1', 42]}).avoidedBy,
        ['p1'],
      );
    });

    test('quantityLabel zonder eenheid = het getal alleen', () {
      final entry = MissingItemEntry.fromJson({'name': 'X', 'quantity': 0.5});
      expect(entry.quantityLabel, '0,5');
    });
  });

  group('MissingItems', () {
    test('volledige payload', () {
      final missing = MissingItems.fromJson({
        'from': '2026-12-21',
        'mealsCount': 3,
        'items': [
          {'name': 'Kip', 'quantity': 1, 'unit': 'kg'},
        ],
        'unavailable': false,
      });
      expect(missing.from, '2026-12-21');
      expect(missing.mealsCount, 3);
      expect(missing.items, hasLength(1));
      expect(missing.items.first.name, 'Kip');
      expect(missing.unavailable, isFalse);
    });

    test('deels lege payload → safe-defaults', () {
      final missing = MissingItems.fromJson({});
      expect(missing.from, isEmpty);
      expect(missing.mealsCount, 0);
      expect(missing.items, isEmpty);
      expect(missing.unavailable, isFalse);
    });
  });

  group('FromMissingResult', () {
    test('added + skipped', () {
      final result = FromMissingResult.fromJson({
        'added': [
          {'id': 'a1', 'name': 'Kip'},
        ],
        'skipped': 2,
      });
      expect(result.added, hasLength(1));
      expect(result.added.first.id, 'a1');
      expect(result.skipped, 2);
    });

    test('lege payload → niets toegevoegd, niets overgeslagen', () {
      final result = FromMissingResult.fromJson({});
      expect(result.added, isEmpty);
      expect(result.skipped, 0);
    });
  });

  group('formatQuantity', () {
    test('hele getal zonder decimaal-rest', () {
      expect(formatQuantity(1.0), '1');
      expect(formatQuantity(500), '500');
    });
    test('decimaal → Nederlands komma', () {
      expect(formatQuantity(0.75), '0,75');
      expect(formatQuantity(1.5), '1,5');
    });
    test('nauwe getallen (vlaggen-ruis) worden afgerond op 4 decimalen',
        () {
      // 0.1 + 0.2 = 0.30000000000000004 → moet netjes "0,3" zijn.
      expect(formatQuantity(0.1 + 0.2), '0,3');
    });
  });
}
