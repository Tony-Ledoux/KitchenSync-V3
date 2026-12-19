// Planning-modellen (API.md §5, v0.1.33) — 1-op-1 met de planning-service
// DTO's, zodat API-responses direct geparst kunnen worden.

/// Type van een geplande maaltijd (API: `MAIN` | `DESSERT`).
enum MealType { main, dessert }

extension MealTypeX on MealType {
  String get label => switch (this) {
        MealType.main => 'Hoofdgerecht',
        MealType.dessert => 'Dessert',
      };

  /// De API-waarde (uppercase) voor request-bodies.
  String get toApi => switch (this) {
        MealType.main => 'MAIN',
        MealType.dessert => 'DESSERT',
      };

  /// Parse de API-waarde (`MAIN`/`DESSERT`, case-insensitief).
  static MealType parse(String? value) => switch (value?.toUpperCase()) {
        'DESSERT' => MealType.dessert,
        _ => MealType.main,
      };
}

/// Geplande maaltijd (API.md §5 `Meal`): een recept op een dag, als
/// hoofdgerecht óf dessert. [recipeSnapshotName] = de naam op het moment
/// van plannen (wijzigingen aan het recept veranderen de planning niet).
class Meal {
  const Meal({
    required this.id,
    required this.date,
    required this.recipeId,
    required this.recipeSnapshotName,
    required this.type,
    this.createdAt,
    this.updatedAt,
  });

  final String id;

  /// Datums reizen als ISO `YYYY-MM-DD`-strings (LocalDate; API.md §1.1).
  final String date;

  final String recipeId;

  final String recipeSnapshotName;

  final MealType type;

  final String? createdAt;
  final String? updatedAt;

  factory Meal.fromJson(Map<String, dynamic> json) => Meal(
        id: json['id'] as String? ?? '',
        date: json['date'] as String? ?? '',
        recipeId: json['recipeId'] as String? ?? '',
        recipeSnapshotName: json['recipeSnapshotName'] as String? ?? '',
        type: MealTypeX.parse(json['type'] as String?),
        createdAt: json['createdAt'] as String?,
        updatedAt: json['updatedAt'] as String?,
      );
}

/// Eén gerangschikt recept (API.md §5): [score] = gewogen gemiddelde van
/// de ratings van de aanwezige profielen (verjaardag ×2); `null` = geen
/// enkele aanwezige heeft gerateerd (neutraal). [warnings] bij een niet-
/// controleerbaar ingrediënt ("niet controleerbaar op allergenen").
class RankedRecipe {
  const RankedRecipe({
    required this.recipeId,
    required this.name,
    this.score,
    this.warnings = const [],
  });

  final String recipeId;
  final String name;
  final double? score;
  final List<String> warnings;

  factory RankedRecipe.fromJson(Map<String, dynamic> json) => RankedRecipe(
        recipeId: json['recipeId'] as String? ?? '',
        name: json['name'] as String? ?? '',
        score: (json['score'] as num?)?.toDouble(),
        warnings: (json['warnings'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<String>()
            .toList(),
      );
}

/// Eén dag van het weekoverzicht (API.md §5 `WeekDayDto`): [main]/[dessert]
/// = de geplande [Meal] of `null`; [birthday] = profielen met verjaardag op
/// die dag; [birthdayAbsent] = minstens één jarige staat die dag afwezig;
/// [present]/[absent] afgeleid van de aanwezigheid (leeg absent = iedereen
/// aanwezig).
class WeekDay {
  const WeekDay({
    required this.date,
    this.main,
    this.dessert,
    this.birthday = const [],
    this.birthdayAbsent = false,
    this.present = const [],
    this.absent = const [],
  });

  final String date;
  final Meal? main;
  final Meal? dessert;
  final List<String> birthday;
  final bool birthdayAbsent;
  final List<String> present;
  final List<String> absent;

  factory WeekDay.fromJson(Map<String, dynamic> json) => WeekDay(
        date: json['date'] as String? ?? '',
        main: json['main'] is Map<String, dynamic>
            ? Meal.fromJson(json['main'] as Map<String, dynamic>)
            : null,
        dessert: json['dessert'] is Map<String, dynamic>
            ? Meal.fromJson(json['dessert'] as Map<String, dynamic>)
            : null,
        birthday: (json['birthday'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<String>()
            .toList(),
        birthdayAbsent: json['birthdayAbsent'] as bool? ?? false,
        present: (json['present'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<String>()
            .toList(),
        absent: (json['absent'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<String>()
            .toList(),
      );
}

/// Weekoverzicht (API.md §5 `WeekResponse`): 7 dagen vanaf [from].
class Week {
  const Week({required this.from, required this.days});

  final String from;
  final List<WeekDay> days;

  factory Week.fromJson(Map<String, dynamic> json) => Week(
        from: json['from'] as String? ?? '',
        days: (json['days'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map(WeekDay.fromJson)
            .toList(),
      );
}

/// Afwezigheden van één dag (API.md §5 `PresenceDto`): [absent] = alleen
/// expliciet afwezig (leeg = iedereen aanwezig).
class PresenceDay {
  const PresenceDay({required this.date, this.absent = const []});

  final String date;
  final List<String> absent;

  factory PresenceDay.fromJson(Map<String, dynamic> json) => PresenceDay(
        date: json['date'] as String? ?? '',
        absent: (json['absent'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<String>()
            .toList(),
      );
}

/// Eén dag van het weekmenu-voorstel (API.md §5 `WeekMenuDay`): [main] of
/// [dessert] = `null` als er geen veilig recept was (dan staat de reden in
/// [warnings]). [reason] (optioneel) wordt alleen gevuld door de
/// AI-generatie (`POST /ai/suggest-menu`, API.md §8); de deterministische
/// motor vult hem niet.
class WeekMenuDay {
  const WeekMenuDay({
    required this.date,
    this.birthday = const [],
    this.birthdayAbsent = false,
    this.main,
    this.dessert,
    this.warnings = const [],
    this.reason,
  });

  final String date;
  final List<String> birthday;
  final bool birthdayAbsent;
  final RankedRecipe? main;
  final RankedRecipe? dessert;
  final List<String> warnings;

  /// AI-toelichting (max 200 tekens, server-side afgekapt); `null` = geen.
  final String? reason;

  factory WeekMenuDay.fromJson(Map<String, dynamic> json) => WeekMenuDay(
        date: json['date'] as String? ?? '',
        birthday: (json['birthday'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<String>()
            .toList(),
        birthdayAbsent: json['birthdayAbsent'] as bool? ?? false,
        main: json['main'] is Map<String, dynamic>
            ? RankedRecipe.fromJson(json['main'] as Map<String, dynamic>)
            : null,
        dessert: json['dessert'] is Map<String, dynamic>
            ? RankedRecipe.fromJson(json['dessert'] as Map<String, dynamic>)
            : null,
        warnings: (json['warnings'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<String>()
            .toList(),
        reason: json['reason'] as String?,
      );
}

/// Weekmenu-voorstel (API.md §5 `WeekMenuProposal`) — retour van
/// `POST /planning/week-menu` én `POST /ai/suggest-menu` (met per dag
/// [WeekMenuDay.reason]). **Niet opgeslagen**: de app toont het voorstel
/// en `apply`-t expliciet via `POST /planning/week-menu/apply`.
///
/// [safeCount]/[excludedCount] = de unieke recepten die de strikte
/// veiligheidsfilter halen, respectievelijk uitgesloten worden (unie over
/// alle profielen; API.md §5).
class WeekMenuProposal {
  const WeekMenuProposal({
    required this.from,
    required this.safeCount,
    required this.excludedCount,
    required this.days,
  });

  final String from;
  final int safeCount;
  final int excludedCount;
  final List<WeekMenuDay> days;

  factory WeekMenuProposal.fromJson(Map<String, dynamic> json) =>
      WeekMenuProposal(
        from: json['from'] as String? ?? '',
        safeCount: (json['safeCount'] as num?)?.toInt() ?? 0,
        excludedCount: (json['excludedCount'] as num?)?.toInt() ?? 0,
        days: (json['days'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map(WeekMenuDay.fromJson)
            .toList(),
      );
}

/// Het 7-daags venster voor [apply] (API.md §5): één maaltijd op een dag
/// in het venster `[from … from+6]`.
class ApplyMealEntry {
  const ApplyMealEntry({
    required this.date,
    required this.recipeId,
    required this.type,
  });

  final String date;
  final String recipeId;

  /// `MAIN` | `DESSERT` (de API-waarde, uppercase).
  final String type;

  Map<String, dynamic> toBody() => {
        'date': date,
        'recipeId': recipeId,
        'type': type,
      };
}

/// Eerstvolgende maandag = [today] zelf of de eerstvolgende maandag
/// daarna — spiegelbeeld van de server-default
/// (`WeekMenuService.nextMonday`, API.md §5: "default eerstvolgende
/// maandag").
String nextMonday([DateTime? now]) {
  final d = (now ?? DateTime.now())
      .copyWith(hour: 0, minute: 0, second: 0, millisecond: 0, microsecond: 0);
  var date = d;
  while (date.weekday != DateTime.monday) {
    date = date.add(const Duration(days: 1));
  }
  return toIsoDate(date);
}

/// [DateTime] → ISO `YYYY-MM-DD` (de vorm die de API aanneemt, API.md §1.1).
String toIsoDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

/// ISO `YYYY-MM-DD` → [DateTime] (lokale middernacht). `null`/ongeldig →
/// `null` (de UI toont dan de ruwe string of een neutrale label).
DateTime? parseIsoDate(String? value) {
  if (value == null) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
  if (m == null) return null;
  return DateTime(
      int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
}

/// ISO-datum → "ma 22 dec". Vaste NL-namen: de app toont overal
/// Nederlandstalige strings, en Flutter 3.47+ heeft de oude
/// `weekdayShortNames`/`monthNames`-getters van de localizations-classes
/// verwijderd (nu alleen nog `formatXxxDate`-methodes) — dus de ingebouwde
/// lijsten hieronder zijn de robuuste bron (werk ook in test-harnesses
/// zonder localizations-delegates).
String formatDayName(String iso) {
  final date = parseIsoDate(iso);
  if (date == null) return iso;
  return '${_nlWeekdayShort[date.weekday - 1]} ${date.day} ${_nlMonths[date.month - 1]}';
}

const _nlWeekdayShort = [
  'ma', 'di', 'wo', 'do', 'vr', 'za', 'zo',
];

const _nlMonths = [
  'jan', 'feb', 'mrt', 'apr', 'mei', 'jun',
  'jul', 'aug', 'sep', 'okt', 'nov', 'dec',
];
