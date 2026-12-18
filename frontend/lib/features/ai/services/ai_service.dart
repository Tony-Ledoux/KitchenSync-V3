import 'dart:async';
import 'dart:math';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/features/planning/models/planning.dart';

import '../models/ai_settings.dart';
import '../models/recipe_proposal.dart';

/// AI-instellingen per huishouden (API.md §8, v0.1.21):
/// `GET/PUT/DELETE /ai/settings` + `GET /ai/models`.
///
/// De tenant-context komt uit de gateway-headers (`X-User-Id`,
/// `X-Household-Id`, `X-Household-Role` — uit de JWT van het **actieve**
/// huishouden; API.md §2.2/§2.3) — deze service stuurt dus géén
/// `householdId` mee: het actieve huishouden uit de sessie is het
/// bedoelde huishouden (zelfde conventie als HouseholdService).
///
/// Rollen (de backend beslist, API.md §8):
/// - OWNER: `PUT`/`DELETE /ai/settings`;
/// - elk lid: `GET /ai/settings`, `GET /ai/models`.
/// Als een MEMBER probeert te schrijven → `403 FORBIDDEN` ([ApiException])
/// en de UI toont de servermelding.
///
/// De API-key reist **nooit** via deze service heen: `PUT /ai/settings`
/// krijgt hem hooguit één keer mee (nieuw opslaan/wijzigen) en de
/// response bevat hoogstens [AiSettingsView.keyPreview].
class AiService {
  AiService(this._api);

  final ApiClient _api;

  /// `GET /ai/settings` — de instelling zoals alle leden die zien.
  Future<AiSettingsView> getSettings() async {
    final json = await _api.call('GET', '/ai/settings');
    return AiSettingsView.fromJson((json as Map).cast<String, dynamic>());
  }

  /// `PUT /ai/settings` (OWNER).
  ///
  /// - [baseUrl]: altijd meegegeven (verplicht; moet met `http://` of
  ///   `https://` beginnen, anders `400 VALIDATION_ERROR`);
  /// - [apiKey]: alleen meesturen als er een nieuwe/in een gewijzigde is
  ///   ingetypt — weggelaten = de bestaande key blijft (het is onmogelijk
  ///   om de huidige op te vragen: die komt nooit terug);
  /// - [model]: lege/`null` waarde = wissen (provider-default).
  ///
  /// Retourneert de nieuwe view (met `keyPreview`).
  Future<AiSettingsView> saveSettings({
    required String baseUrl,
    String? apiKey,
    String? model,
  }) async {
    final body = <String, dynamic>{
      'baseUrl': baseUrl,
      if (apiKey != null && apiKey.isNotEmpty) 'apiKey': apiKey,
      'model': model ?? '',
    };
    final json = await _api.call('PUT', '/ai/settings', body: body);
    return AiSettingsView.fromJson((json as Map).cast<String, dynamic>());
  }

  /// `DELETE /ai/settings` (OWNER): instelling + opgeslagen key wissen
  /// (204, geen body).
  Future<void> deleteSettings() async {
    await _api.call('DELETE', '/ai/settings');
  }

  /// `GET /ai/models` — proxy naar `{base}/models` met de **opgeslagen**
  /// key als Bearer-token. Nog geen instelling → `400 LLM_CONFIG_MISSING`;
  /// provider-fout → `502 LLM_UPSTREAM_ERROR` (Nederlands, sans-key).
  Future<List<AiModel>> listModels() async {
    final list = await _api.call('GET', '/ai/models');
    return (list as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(AiModel.fromJson)
        .toList();
  }

  /// `POST /ai/generate-recipe` (API.md §8, v0.1.26): de LLM stelt **één**
  /// recept voor op basis van het huishoudens-context (producten,
  /// bestaande recepten, allergenen + te-voorkomende producten van alle
  /// leden/kinderen).
  ///
  /// **Alleen een voorstel** — de service bewaart niets; het opslaan
  /// gebeurt na expliciete goedkeuring via `POST /recipes` (en
  /// `POST /recipes/products` voor de ontbrekende producten).
  ///
  /// - [description]: vrije omschrijving (max 500 tekens), optioneel;
  /// - [category]: wenselijke recept-categorie-slug (API.md §4), optioneel;
  /// - [portions]: gewenste porties (1–30), optioneel.
  ///
  /// De LLM-call duurt lang (tot ~2 min) → een grotere timeout dan het
  /// 30s-default. Onherkenbaar/allergeen-gevoelig antwoord van de LLM →
  /// `502 LLM_RESPONSE_INVALID` ([ApiException]); nog geen instelling →
  /// `400 LLM_CONFIG_MISSING`; zusterservices onbereikbaar →
  /// `502 CONTEXT_UNAVAILABLE`.
  ///
  /// [cancel]: de call annuleren (bv. "Annuleer" in de voorstel-sheet) —
  /// gooit [RequestCancelledException] in de caller. Daarnaast stuurt deze
  /// service een best-effort `POST /ai/generate-recipe/cancel` (zelfde
  /// [X-Request-Id]) zodat de server de in-vlucht-provider-call afbreekt en
  /// er geen credits meer verbranden nadat de gebruiker opgegeven heeft —
  /// de lokale race maakt de UI alleen direct los, de server stopt echt.
  Future<RecipeProposal> generateRecipe({
    String? description,
    String? category,
    int? portions,
    CancelSignal? cancel,
  }) async {
    final body = <String, dynamic>{};
    final d = description?.trim();
    if (d != null && d.isNotEmpty) body['description'] = d;
    final c = category?.trim();
    if (c != null && c.isNotEmpty) body['category'] = c;
    if (portions != null) body['portions'] = portions;

    // Correlatie-id voor de generate/cancel-paar: dezelfde id reist mee op
    // beide calls, zodat de server weet welke in-vlucht LLM-call te stoppen.
    final requestId = _requestId();

    // "Annuleer" → server-side abort (best-effort; zie [_fireCancel]).
    if (cancel != null) {
      unawaited(cancel.cancelled.then((_) => _fireCancel(requestId)));
    }

    final json = await _api.call(
      'POST',
      '/ai/generate-recipe',
      body: body,
      headers: {'X-Request-Id': requestId},
      timeout: const Duration(minutes: 2),
      cancel: cancel,
    );
    return RecipeProposal.fromJson(
        (json as Map).cast<String, dynamic>());
  }

  /// `POST /ai/suggest-menu` (API.md §8, v0.1.33): AI-weekmenu. De server
  /// roept eerst de **deterministische planning-motor** aan
  /// (veiligheidsfilter + per-dag kandidatenlijsten) en laat de LLM
  /// daar uitsluitend onder kiezen, met per dag een [WeekMenuDay.reason].
  ///
  /// Retour = [WeekMenuProposal] — **zelfde vorm** als
  /// `POST /planning/week-menu` (API.md §5), dus één model voor beide
  /// motoren. Niet opgeslagen: de app `apply`-t expliciet via
  /// `POST /planning/week-menu/apply` (PlanningService).
  ///
  /// [from] = eerste dag (default eerstvolgende maandag, server-side).
  ///
  /// De LLM-call duurt lang (tot ~2 min) → grotere timeout + [cancel]
  /// (zelfde patroon als [generateRecipe]): "Annuleer" gooit
  /// [RequestCancelledException] in de caller én stuurt best-effort
  /// `POST /ai/suggest-menu/cancel` (zelfde [X-Request-Id]) zodat de
  /// server de in-vlucht-provider-call afbreekt en er geen credits meer
  /// verbranden. Fouten: `400 LLM_CONFIG_MISSING` (nog geen instelling) ·
  /// `502 CONTEXT_UNAVAILABLE` (planning-service onbereikbaar) ·
  /// `502 LLM_RESPONSE_INVALID`.
  Future<WeekMenuProposal> suggestMenu({
    String? from,
    CancelSignal? cancel,
  }) async {
    final requestId = _requestId();
    if (cancel != null) {
      unawaited(cancel.cancelled.then((_) => _fireCancelMenu(requestId)));
    }
    final json = await _api.call(
      'POST',
      '/ai/suggest-menu',
      body: from != null ? {'from': from} : null,
      headers: {'X-Request-Id': requestId},
      timeout: const Duration(minutes: 2),
      cancel: cancel,
    );
    return WeekMenuProposal.fromJson(
        (json as Map).cast<String, dynamic>());
  }

  /// Server-side annulering van een lopende `suggest-menu`-call
  /// (`POST /ai/suggest-menu/cancel`, zelfde [X-Request-Id]) — dezelfde
  /// best-effort-afhandeling als [_fireCancel] (het resultaat verandert
  /// niets aan de al-afgelopen race in de UI).
  Future<void> _fireCancelMenu(String requestId) async {
    try {
      await _api.call(
        'POST',
        '/ai/suggest-menu/cancel',
        headers: {'X-Request-Id': requestId},
      );
    } on Object catch (_) {
      // 404 (reeds afgerond), timeout, netwerk: bewust genegeerd.
    }
  }

  /// Eénmalige correlatie-id voor de generate/cancel-paar (client-kant).
  /// Geen uuid-pakket nodig: timestamp + 8 hex-tekens is ruim voldoende als
  /// unieke key in het korte leven van een in-vlucht call.
  static String _requestId() {
    final r = Random.secure();
    final hex = StringBuffer();
    for (var i = 0; i < 8; i++) {
      hex.write(r.nextInt(16).toRadixString(16));
    }
    return '${DateTime.now().microsecondsSinceEpoch}-$hex';
  }

  /// Server-side annulering (API.md §8): de in-vlucht-provider-call afbreken
  /// (`POST /ai/generate-recipe/cancel`, zelfde [X-Request-Id]) zodat de
  /// provider stopt en er geen credits meer verbranden.
  ///
  /// Best-effort: het resultaat (204 "geannuleerd" / 404 "niet (meer)
  /// actief" / netwerkfout) verandert niets aan de al-afgelopen race in de
  /// UI — de gebruiker heeft al gekozen te stoppen. Daarom alle fouten
  /// slikken, in plaats van ze als unhandled error te laten drijven.
  Future<void> _fireCancel(String requestId) async {
    try {
      await _api.call(
        'POST',
        '/ai/generate-recipe/cancel',
        headers: {'X-Request-Id': requestId},
      );
    } on Object catch (_) {
      // 404 (reeds afgerond), timeout, netwerk: bewust genegeerd.
    }
  }
}
