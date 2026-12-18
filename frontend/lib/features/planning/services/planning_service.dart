import 'package:frontend/core/data/api_client.dart';

import '../models/planning.dart';

/// Weekplanning (API.md §5, v0.1.33): weekoverzicht, maaltijden per dag
/// (hoofd + dessert), aanwezigheid per dag, gerangschikte receptenvoor-
/// stellen en het weekmenu (deterministische generator + `apply`).
///
/// De tenant-context (`householdId`) komt uitsluitend uit de
/// gateway-headers (AGENTS.md) — geen enkele body hieronder bevat die.
///
/// **Weekmenu** (API.md §5): de generator is veiligheid-voór-keur (strikte
/// filter op allergenen + te-voorkomende producten van de aanwezige
/// profielen die dag, dan scoring met verjaardag ×2 en variëteit). Het
/// voorstel is **niet opgeslagen** — [applyWeekMenu] vervangt het
/// 7-daags venster `[from … from+6]` atoom.
class PlanningService {
  PlanningService(this._api);

  final ApiClient _api;

  // ── Weekoverzicht ─────────────────────────────────────────────────────

  /// `GET /planning/week?from=YYYY-MM-DD` — 7 dagen vanaf [from]
  /// (default = eerstvolgende maandag; API.md §5).
  Future<Week> week({String? from}) async {
    final path = from != null && from.isNotEmpty
        ? '/planning/week?from=${Uri.encodeQueryComponent(from)}'
        : '/planning/week';
    final json = await _api.call('GET', path);
    return Week.fromJson(_map(json));
  }

  // ── Maaltijden (CRUD) ─────────────────────────────────────────────────

  /// `POST /planning/meals` — maaltijd plannen: `{date, recipeId, type}`.
  /// Het recept moet van dit huishouden óf globaal zijn (anders
  /// `404 RESOURCE_NOT_FOUND`); al een maaltijd met hetzelfde [type] op
  /// die dag → `409 CONFLICT`.
  Future<Meal> createMeal({
    required String date,
    required String recipeId,
    required MealType type,
  }) async {
    final json = await _api.call('POST', '/planning/meals', body: {
      'date': date,
      'recipeId': recipeId,
      'type': type.toApi,
    }) as Map<String, dynamic>;
    return Meal.fromJson(json);
  }

  /// `PATCH /planning/meals/{id}` — dag verplaatsen en/of recept wijzigen
  /// (alleen meegegeven velden; `null` = ongewijzigd). Retour = de
  /// bijgewerkte [Meal].
  Future<Meal> updateMeal(
    String id, {
    String? date,
    String? recipeId,
  }) async {
    final body = <String, dynamic>{};
    if (date != null) body['date'] = date;
    if (recipeId != null) body['recipeId'] = recipeId;
    final json = await _api
        .call('PATCH', '/planning/meals/$id', body: body) as Map<String, dynamic>;
    return Meal.fromJson(json);
  }

  /// `DELETE /planning/meals/{id}` → `204`.
  Future<void> deleteMeal(String id) async {
    await _api.call('DELETE', '/planning/meals/$id');
  }

  // ── Receptenvoorstellen (de picker) ───────────────────────────────────

  /// `GET /planning/suggestions?date=&type=` — de veiligheidsgefilterde
  /// recepten voor die dag, gerangschikt (API.md §5): [type] verplicht —
  /// [MealType.dessert] = alleen recept-categorie `desserts-gebak`;
  /// [MealType.main] = alles behalve `desserts-gebak`.
  Future<List<RankedRecipe>> suggestions({
    required String date,
    required MealType type,
  }) async {
    final json = await _api.call('GET', '/planning/suggestions'
        '?date=${Uri.encodeQueryComponent(date)}'
        '&type=${type.toApi}');
    final list = json is List<dynamic> ? json : const <dynamic>[];
    return list
        .whereType<Map<String, dynamic>>()
        .map(RankedRecipe.fromJson)
        .toList();
  }

  // ── Aanwezigheid per dag ──────────────────────────────────────────────

  /// `GET /planning/presence?from=&to=` — per dag in het venster:
  /// `{date, absent: [profileId]}` (alleen expliciet afwezig; leeg =
  /// iedereen aanwezig).
  Future<List<PresenceDay>> presence({
    required String from,
    required String to,
  }) async {
    final json = await _api.call('GET', '/planning/presence'
        '?from=${Uri.encodeQueryComponent(from)}'
        '&to=${Uri.encodeQueryComponent(to)}');
    final list = json is List<dynamic> ? json : const <dynamic>[];
    return list
        .whereType<Map<String, dynamic>>()
        .map(PresenceDay.fromJson)
        .toList();
  }

  /// `PATCH /planning/presence/{date}` — **volledige vervanging** voor die
  /// dag: [absent] = de afwezige profiel-ids (`[]` = iedereen aanwezig).
  /// Ieder id moet lid óf kind zijn, anders `404 RESOURCE_NOT_FOUND`.
  Future<PresenceDay> patchPresence(String date, List<String> absent) async {
    final json = await _api
        .call('PATCH', '/planning/presence/$date', body: {
      'absentProfileIds': absent,
    }) as Map<String, dynamic>;
    return PresenceDay.fromJson(json);
  }

  // ── Weekmenu ──────────────────────────────────────────────────────────

  /// `POST /planning/week-menu` — weekmenu genereren (deterministisch,
  /// AI-vrij, werkt zonder LLM-instelling; API.md §5). [from] = eerste dag
  /// (default eerstvolgende maandag). Retour = [WeekMenuProposal]
  /// (**niet opgeslagen**).
  Future<WeekMenuProposal> generateWeekMenu({String? from}) async {
    final json = await _api
        .call('POST', '/planning/week-menu', body: from != null ? {'from': from} : null);
    return WeekMenuProposal.fromJson(_map(json));
  }

  /// `POST /planning/week-menu/apply` — het 7-daags venster
  /// `[from … from+6]` atoom vervangen door [meals] (bestaande maaltijden
  /// in dat venster worden eerst verwijderd). Retour =
  /// `{from, meals: [Meal]}`.
  Future<({String from, List<Meal> meals})> applyWeekMenu({
    required String from,
    required List<ApplyMealEntry> meals,
  }) async {
    final json = await _api.call('POST', '/planning/week-menu/apply', body: {
      'from': from,
      'days': [for (final m in meals) m.toBody()],
    }) as Map<String, dynamic>;
    final list = json['meals'] as List<dynamic>? ?? const <dynamic>[];
    return (
      from: json['from'] as String? ?? from,
      meals: list
          .whereType<Map<String, dynamic>>()
          .map(Meal.fromJson)
          .toList(),
    );
  }

  static Map<String, dynamic> _map(Object? json) =>
      json is Map<String, dynamic> ? json : const <String, dynamic>{};
}
