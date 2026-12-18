import 'package:flutter_test/flutter_test.dart';

import 'package:frontend/features/planning/models/planning.dart';

/// Unit-tests voor de planning-modellen (API.md §5, v0.1.33) en de
/// datum-helpers: 1-op-1 met de planning-service DTO's (lenient bij
/// ontbrekende velden, JSON-arrays/strings direct parsbaar) en de
/// NL-datumnaam-helpers (ongevulde `formatDayName`, ISO-conversie,
/// `nextMonday`).
void main() {
  // ── MealType ──────────────────────────────────────────────────────────

  group('MealTypeX', () {
    test('parse: uppercase API-waarden, case-insensitief, default MAIN', () {
      expect(MealTypeX.parse('MAIN'), MealType.main);
      expect(MealTypeX.parse('DESSERT'), MealType.dessert);
      expect(MealTypeX.parse('main'), MealType.main);
      expect(MealTypeX.parse('dessert'), MealType.dessert);
      // Onbekend/null → hoofdgerecht (de safe default).
      expect(MealTypeX.parse(null), MealType.main);
      expect(MealTypeX.parse('SOUP'), MealType.main);
    });

    test('toApi: de uppercase API-waarden', () {
      expect(MealType.main.toApi, 'MAIN');
      expect(MealType.dessert.toApi, 'DESSERT');
    });

    test('label: de Nederlandse naam', () {
      expect(MealType.main.label, 'Hoofdgerecht');
      expect(MealType.dessert.label, 'Dessert');
    });
  });

  // ── Meal ──────────────────────────────────────────────────────────────

  group('Meal.fromJson', () {
    test('leest het volledige contract (DESSERT)', () {
      final meal = Meal.fromJson(const {
        'id': 'm1',
        'date': '2026-12-21',
        'recipeId': 'r1',
        'recipeSnapshotName': 'Kip met groenten',
        'type': 'DESSERT',
        'createdAt': '2026-12-18T09:00:00Z',
        'updatedAt': '2026-12-18T10:00:00Z',
      });
      expect(meal.id, 'm1');
      expect(meal.date, '2026-12-21');
      expect(meal.recipeId, 'r1');
      expect(meal.recipeSnapshotName, 'Kip met groenten');
      expect(meal.type, MealType.dessert);
      expect(meal.createdAt, '2026-12-18T09:00:00Z');
      expect(meal.updatedAt, '2026-12-18T10:00:00Z');
    });

    test('is lenient: ontbrekende optionele velden → null/empty', () {
      final meal = Meal.fromJson(const {
        'id': 'm2',
        'date': '2026-12-21',
        'recipeId': 'r1',
        'recipeSnapshotName': 'Borrel',
      });
      // Geen type → default MAIN.
      expect(meal.type, MealType.main);
      expect(meal.createdAt, isNull);
      expect(meal.updatedAt, isNull);
    });
  });

  // ── RankedRecipe ──────────────────────────────────────────────────────

  group('RankedRecipe.fromJson', () {
    test('leest score (num→double) + warnings', () {
      final r = RankedRecipe.fromJson(const {
        'recipeId': 'r1',
        'name': 'Kip met groenten',
        'score': 4,
        'warnings': ['niet controleerbaar op allergenen'],
      });
      expect(r.recipeId, 'r1');
      expect(r.name, 'Kip met groenten');
      expect(r.score, 4.0);
      expect(r.warnings, ['niet controleerbaar op allergenen']);
    });

    test('is lenient: score null (neutraal), geen warnings', () {
      final r = RankedRecipe.fromJson(const {
        'recipeId': 'r2',
        'name': 'Borrel',
      });
      expect(r.score, isNull);
      expect(r.warnings, isEmpty);
    });
  });

  // ── WeekDay / Week ────────────────────────────────────────────────────

  group('WeekDay.fromJson', () {
    test('leest main + dessert + verjaardag + afwezigheid', () {
      final day = WeekDay.fromJson(const {
        'date': '2026-12-21',
        'main': {
          'id': 'm1',
          'date': '2026-12-21',
          'recipeId': 'r1',
          'recipeSnapshotName': 'Kip',
          'type': 'MAIN',
        },
        'dessert': {
          'id': 'm2',
          'date': '2026-12-21',
          'recipeId': 'r2',
          'recipeSnapshotName': 'Taart',
          'type': 'DESSERT',
        },
        'birthday': ['u1'],
        'birthdayAbsent': true,
        'present': ['u2'],
        'absent': ['c1'],
      });
      expect(day.main, isNotNull);
      expect(day.main!.recipeSnapshotName, 'Kip');
      expect(day.dessert, isNotNull);
      expect(day.dessert!.type, MealType.dessert);
      expect(day.birthday, ['u1']);
      expect(day.birthdayAbsent, isTrue);
      expect(day.present, ['u2']);
      expect(day.absent, ['c1']);
    });

    test('is lenient: lege dag (geen maaltijden/badges)', () {
      final day = WeekDay.fromJson(const {
        'date': '2026-12-22',
      });
      expect(day.main, isNull);
      expect(day.dessert, isNull);
      expect(day.birthday, isEmpty);
      expect(day.birthdayAbsent, isFalse);
      expect(day.present, isEmpty);
      expect(day.absent, isEmpty);
    });
  });

  group('Week.fromJson', () {
    test('leest from + 7 dagen', () {
      final week = Week.fromJson({
        'from': '2026-12-21',
        'days': [
          const {'date': '2026-12-21'},
          const {'date': '2026-12-22'},
          const {'date': '2026-12-23'},
          const {'date': '2026-12-24'},
          const {'date': '2026-12-25'},
          const {'date': '2026-12-26'},
          const {'date': '2026-12-27'},
        ],
      });
      expect(week.from, '2026-12-21');
      expect(week.days, hasLength(7));
      expect(week.days.last.date, '2026-12-27');
    });

    test('is lenient: ontbrekende days → leeg', () {
      final week = Week.fromJson(const {'from': '2026-12-21'});
      expect(week.days, isEmpty);
    });
  });

  // ── PresenceDay ───────────────────────────────────────────────────────

  group('PresenceDay.fromJson', () {
    test('leest date + afwezige profiel-ids', () {
      final p = PresenceDay.fromJson(const {
        'date': '2026-12-21',
        'absent': ['u1', 'c1'],
      });
      expect(p.date, '2026-12-21');
      expect(p.absent, ['u1', 'c1']);
    });

    test('is lenient: leeg absent = iedereen aanwezig', () {
      final p = PresenceDay.fromJson(const {'date': '2026-12-21'});
      expect(p.absent, isEmpty);
    });
  });

  // ── WeekMenuDay / WeekMenuProposal ────────────────────────────────────

  group('WeekMenuDay.fromJson', () {
    test('leest main/dessert + warnings + AI-reason', () {
      final day = WeekMenuDay.fromJson(const {
        'date': '2026-12-21',
        'birthday': ['u1'],
        'birthdayAbsent': true,
        'main': {
          'recipeId': 'r1',
          'name': 'Kip met groenten',
          'score': 4.5,
        },
        'dessert': {
          'recipeId': 'r3',
          'name': 'Verjaardagstaart',
          'score': 3.0,
        },
        'warnings': ['geen veilig hoofdgerecht gevonden'],
        'reason': 'Jarige Sara houdt het meest van kip.',
      });
      expect(day.main, isNotNull);
      expect(day.main!.name, 'Kip met groenten');
      expect(day.dessert, isNotNull);
      expect(day.dessert!.recipeId, 'r3');
      expect(day.warnings, ['geen veilig hoofdgerecht gevonden']);
      expect(day.reason, 'Jarige Sara houdt het meest van kip.');
    });

    test('is lenient: null main/dessert (geen veilig recept) + reason', () {
      final day = WeekMenuDay.fromJson(const {
        'date': '2026-12-22',
      });
      expect(day.main, isNull);
      expect(day.dessert, isNull);
      expect(day.reason, isNull);
    });
  });

  group('WeekMenuProposal.fromJson', () {
    test('leest safeCount/excludedCount + dagen (zelfde vorm §5 + §8)', () {
      final p = WeekMenuProposal.fromJson({
        'from': '2026-12-21',
        'safeCount': 5,
        'excludedCount': 3,
        'days': [const {'date': '2026-12-21'}],
      });
      expect(p.from, '2026-12-21');
      expect(p.safeCount, 5);
      expect(p.excludedCount, 3);
      expect(p.days, hasLength(1));
    });
  });

  // ── ApplyMealEntry ────────────────────────────────────────────────────

  group('ApplyMealEntry.toBody', () {
    test('maakt de request-body (uppercase type)', () {
      final entry = ApplyMealEntry(
        date: '2026-12-21',
        recipeId: 'r1',
        type: MealType.dessert.toApi,
      );
      expect(entry.toBody(), {
        'date': '2026-12-21',
        'recipeId': 'r1',
        'type': 'DESSERT',
      });
    });
  });

  // ── Datum-helpers ─────────────────────────────────────────────────────

  group('toIsoDate', () {
    test('zero-padding op maandag en dag', () {
      expect(toIsoDate(DateTime(2026, 1, 5)), '2026-01-05');
      expect(toIsoDate(DateTime(2026, 12, 21)), '2026-12-21');
      expect(toIsoDate(DateTime(2026, 2, 28)), '2026-02-28');
    });
  });

  group('parseIsoDate', () {
    test('valide ISO → lokale middernacht', () {
      final d = parseIsoDate('2026-12-21');
      expect(d, DateTime(2026, 12, 21));
    });

    test('null of verkeerde vorm → null', () {
      expect(parseIsoDate(null), isNull);
      expect(parseIsoDate('21-12-2026'), isNull);
      expect(parseIsoDate('2026/12/21'), isNull);
      expect(parseIsoDate(''), isNull);
      expect(parseIsoDate('2026-12'), isNull);
      // NB: de helper checkt de ISO-vorm (cijfers), niet de bereiken —
      // `DateTime(2026, 13, 40)` normaliseert Dart-side (geen null).
    });
  });

  group('nextMonday', () {
    test('vrijdag → volgende maandag', () {
      // 2026-12-18 is een vrijdag.
      expect(nextMonday(DateTime(2026, 12, 18)), '2026-12-21');
    });

    test('zondag → volgende maandag', () {
      // 2026-12-20 is een zondag.
      expect(nextMonday(DateTime(2026, 12, 20)), '2026-12-21');
    });

    test('maandag → diezelfde dag', () {
      // 2026-12-21 is een maandag → ongewijzigd.
      expect(nextMonday(DateTime(2026, 12, 21)), '2026-12-21');
    });

    test('verwerpt het tijdstip (middernacht)', () {
      // 2026-12-19 14:30 (zaterdag) → maandag 21, ongeacht het tijdstip.
      expect(nextMonday(DateTime(2026, 12, 19, 14, 30)), '2026-12-21');
    });
  });

  group('formatDayName', () {
    test('maandag 21 dec → "ma 21 dec"', () {
      expect(formatDayName('2026-12-21'), 'ma 21 dec');
    });

    test('dinsdag 22 dec → "di 22 dec"', () {
      expect(formatDayName('2026-12-22'), 'di 22 dec');
    });

    test('laatste dag van de week (zondag) → "zo 27 dec"', () {
      // 2026-12-27 is een zondag.
      expect(formatDayName('2026-12-27'), 'zo 27 dec');
    });

    test('ongeldige datum → de ruwe string teruggeven', () {
      expect(formatDayName('niet-geen-datum'), 'niet-geen-datum');
    });
  });
}
