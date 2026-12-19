import 'package:flutter/foundation.dart';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/api_exception.dart';

import '../models/inventory_item.dart';

/// Voorraad (API.md §6 stock-service) van het **actieve huishouden**:
/// `GET/POST /stock/inventory`, `GET /stock/inventory/expiring`,
/// `PATCH/DELETE /stock/inventory/{id}`, `POST …/{id}/consume`,
/// `POST …/{id}/split`.
///
/// De tenant-context komt uit de gateway-headers (`X-Household-Id` etc. —
/// AGENTS.md): de body's bevatten **nooit** een `householdId`.
///
/// Voedselveiligheid (v0.1.29): de **refreeze-guard** geeft
/// [`refreezeRequired`] terug bij verplaatsen/splitsen van een ontdooide
/// item naar een DIEPVRIEZER-locatie zonder bevestiging; de caller toont
/// dan de bevestigingsdialoog en probeert opnieuw met `confirmRefreeze: true`.
class InventoryService {
  InventoryService(this._api);

  final ApiClient _api;

  /// Foutcode uit `docs/API.md` §1.1 (v0.1.29): ontdooide item naar een
  /// DIEPVRIEZER-locatie zonder bevestiging.
  static const String refreezeRequired = 'REFREEZE_CONFIRMATION_REQUIRED';

  /// `true` als [error] de refreeze-guard is (409
  /// `REFREEZE_CONFIRMATION_REQUIRED`).
  static bool isRefreezeRequired(ApiException error) =>
      error.code == refreezeRequired;

  /// App-breed signaal "voorraad veranderd" (v0.1.29): elke succesvolle
  /// mutatie hieronder verhoogt de waarde. De Home-stats-kaart
  /// ("spoedig verlopend" + Inname-teller) en de Inventaris-pagina
  /// luisteren en verversen — zo blijft het dashboard eerlijk zonder
  /// dat services elkaar moeten kennen.
  static final ValueNotifier<int> changed = ValueNotifier(0);

  /// `GET /stock/inventory` — de voorraad van het actieve huishouden.
  ///
  /// Filters (API.md §6): [locationId] = items op die locatie, [staged] =
  /// alleen Inname / alleen weggezet, [expiringWithin] = verval binnen N
  /// dagen (ook al verlopen), [search] = tekst in naam of hoeveelheid.
  /// Sortering is server-side: snelst verlopend eerst, daarna nieuwste.
  Future<List<InventoryItem>> list({
    String? locationId,
    bool? staged,
    int? expiringWithin,
    String? search,
  }) {
    final trimmed = search?.trim();
    // Waarden als [String]: `Uri(queryParameters:)` accepteert géén
    // bool/int-waarden (runtime "type 'bool' is not a subtype of type
    // 'Iterable<dynamic>'") — alleen `String` of `Iterable<String>`.
    final params = <String, String>{
      'locationId': ?locationId,
      'staged': ?(staged?.toString()),
      'expiringWithin': ?(expiringWithin?.toString()),
      'search': ?(trimmed != null && trimmed.isNotEmpty ? trimmed : null),
    };
    final query = params.isEmpty ? '' : '?${Uri(queryParameters: params).query}';
    return _list('GET', '/stock/inventory$query');
  }

  /// `GET /stock/inventory/expiring?days=` — spoedig verlopend voor het
  /// Home-dashboard (default `days` = config `stock.expiry-warning-days`,
  /// dev 7; inclusief al-verlopen).
  Future<List<InventoryItem>> expiring({int days = 7}) =>
      _list('GET', '/stock/inventory/expiring?days=$days');

  /// `GET /stock/inventory/discard-stats` (v0.1.35) — cumulatieve tellers
  /// weggegooid & verlopen voor het Home-dashboard: de laatste 7/30/365
  /// dagen, elk `{expired, discarded}`. Bron: de discard-logs van
  /// `DELETE /stock/inventory/{id}`; `consume` telt níét mee.
  Future<DiscardStats> discardStats() async {
    final json = await _api.call('GET', '/stock/inventory/discard-stats')
        as Map<String, dynamic>;
    return DiscardStats.fromJson(json);
  }

  /// `POST /stock/inventory` — nieuw voorraaditem.
  ///
  /// Exact één van [productId] óf [customName] (server: `400`).
  /// [locationId] afwezig = Inname (staging). [sourceType] + [mealId]/
  /// [recipeId] = restjes-herkomst; zonder [expiresAt] vult de server het
  /// restjes-default in (v0.1.29, per locatietype).
  ///
  /// Structuurde hoeveelheid (v0.1.32): [quantity] (getal > 0) + [unit]
  /// (statisch per item — de basis-eenheid van het product of de eenheid
  /// van het eigen item). Vóór: vrije tekst `quantityText`.
  Future<InventoryItem> create({
    String? locationId,
    String? productId,
    String? customName,
    required double quantity,
    required String unit,
    DateTime? expiresAt,
    String? sourceType,
    String? mealId,
    String? recipeId,
    bool? thawed,
    DateTime? openedAt,
  }) async {
    final body = <String, dynamic>{
      'locationId': ?locationId,
      'productId': ?productId,
      'customName': ?customName,
      'quantity': quantity,
      'unit': unit,
      'expiresAt': ?InventoryItem.localDate(expiresAt),
      'source': ?(sourceType == null && mealId == null && recipeId == null
          ? null
          : <String, dynamic>{
              'type': sourceType ?? 'PREPARED_MEAL',
              'mealId': ?mealId,
              'recipeId': ?recipeId,
            }),
      'thawed': ?thawed,
      'openedAt': ?InventoryItem.localDate(openedAt),
    };
    final json = await _api.call('POST', '/stock/inventory', body: body);
    changed.value++;
    return InventoryItem.fromJson(json as Map<String, dynamic>);
  }

  /// `PATCH /stock/inventory/{id}` — alleen de meegegeven velden
  /// (afwezig = ongewijzigd).
  ///
  /// [staged] = `true` brengt het item terug naar de Inname (wint van
  /// [locationId]). **Thaw (v0.1.29):** verplaatsen uit een DIEPVRIEZER-
  /// locatie zet `thawed = true` (automatisch); [thawed] = user-override.
  /// Verplaatsen **naar** een DIEPVRIEZER-locatie met een ontdooide item
  /// gooit [refreezeRequired] tenzij [confirmRefreeze] = `true`.
  ///
  /// [quantity] (v0.1.32) = de **nieuwe totale** hoeveelheid in de
  /// statische eenheid van het item (getal > 0); afwezig = ongewijzigd.
  Future<InventoryItem> patch(
    String id, {
    String? locationId,
    bool? staged,
    double? quantity,
    DateTime? expiresAt,
    bool? thawed,
    DateTime? openedAt,
    bool? confirmRefreeze,
  }) async {
    final body = <String, dynamic>{
      'locationId': ?locationId,
      'staged': ?staged,
      'quantity': ?quantity,
      // `expiresAt` is tri-state: afwezig = ongewijzigd, `null` = wissen.
      'expiresAt': ?InventoryItem.localDate(expiresAt),
      'thawed': ?thawed,
      'openedAt': ?InventoryItem.localDate(openedAt),
      'confirmRefreeze': ?confirmRefreeze,
    };
    final json = await _api.call('PATCH', '/stock/inventory/$id', body: body);
    changed.value++;
    return InventoryItem.fromJson(json as Map<String, dynamic>);
  }

  /// `DELETE /stock/inventory/{id}` — verwijderen (204, géén body).
  Future<void> delete(String id) async {
    await _api.call('DELETE', '/stock/inventory/$id');
    changed.value++;
  }

  /// `POST /stock/inventory/{id}/consume` — boeking.
  ///
  /// Zonder [usedQuantity] = **volledig** verbruiken → item verdwijnt
  /// (204) → retour `null`. Met [usedQuantity] = **wat je gebruikt hebt**
  /// (v0.1.32): de server trekt af (`rest = quantity − usedQuantity`) →
  /// `200` + item met de rest. Raakt `thawed` én locatie niet aan (v0.1.29).
  Future<InventoryItem?> consume(
    String id, {
    double? usedQuantity,
    String? usedUnit,
  }) async {
    final result = await _api.call(
      'POST',
      '/stock/inventory/$id/consume',
      body: usedQuantity == null
          ? null
          : <String, dynamic>{
              'usedQuantity': usedQuantity,
              'usedUnit': ?usedUnit,
            },
    );
    changed.value++;
    if (result == null) return null;
    return InventoryItem.fromJson(result as Map<String, dynamic>);
  }

  /// `POST /stock/inventory/{id}/split` (v0.1.29; structuurde hoeveelheid
  /// v0.1.32) — een deel afsplitsen als nieuw item (bv. "250 g wegnemen
  /// uit 1 kg").
  ///
  /// [splitQuantity] = wat het **nieuwe** item krijgt; de server trekt af
  /// (het originele item houdt `quantity − splitQuantity`). [splitUnit]
  /// afwijkend van de statische eenheid van het item → server `400`.
  /// [locationId] = waar het nieuwe item naartoe (afwezig = Inname).
  /// Gooit [refreezeRequired] als het stuk in een vriezer gaat terwijl het
  /// ontdooide is, tenzij [confirmRefreeze] = `true`. Retour: het
  /// **nieuwe** item.
  Future<InventoryItem> split(
    String id, {
    required double splitQuantity,
    String? splitUnit,
    String? locationId,
    bool? confirmRefreeze,
  }) async {
    final body = <String, dynamic>{
      'splitQuantity': splitQuantity,
      'splitUnit': ?splitUnit,
      'locationId': ?locationId,
      'confirmRefreeze': ?confirmRefreeze,
    };
    final json = await _api.call(
      'POST',
      '/stock/inventory/$id/split',
      body: body,
    );
    changed.value++;
    return InventoryItem.fromJson(json as Map<String, dynamic>);
  }

  Future<List<InventoryItem>> _list(String method, String path) async {
    final list = await _api.call(method, path) as List<dynamic>?;
    return (list ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(InventoryItem.fromJson)
        .toList();
  }
}
