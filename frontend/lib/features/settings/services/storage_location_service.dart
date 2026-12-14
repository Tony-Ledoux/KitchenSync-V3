import 'package:frontend/core/data/api_client.dart';

import '../models/storage_location.dart';

/// Opslaglocaties van het **actieve huishouden** (API.md §6 stock-service):
/// `GET/POST /stock/locations`, `PATCH/DELETE /stock/locations/{id}`.
///
/// De tenant-context komt uit de gateway-headers (`X-Household-Id` etc. —
/// AGENTS.md): de UI stuurt **nooit** een `householdId` mee in de body,
/// alleen de velden uit het contract (`{type, name}`).
///
/// `DELETE` wijst de server af met `409 CONFLICT` als de locatie nog
/// voorraad bevat (API.md §6).
class StorageLocationService {
  StorageLocationService(this._api);

  final ApiClient _api;

  /// `GET /stock/locations` — de locaties van het actieve huishouden.
  Future<List<StorageLocation>> locations() async {
    final list = await _api.call('GET', '/stock/locations') as List<dynamic>?;
    return (list ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(StorageLocation.fromJson)
        .toList();
  }

  /// `POST /stock/locations`: `{type, name, physicalLocation}` → de nieuwe
  /// locatie. [name] + [physicalLocation] vormen samen de unieke identiteit
  /// in het huishouden (API v0.1.19); een dubbel wordt door de server
  /// afgewezen met `409 CONFLICT`.
  Future<StorageLocation> create({
    required String name,
    required StorageLocationType type,
    required String physicalLocation,
  }) async {
    final json = await _api.call('POST', '/stock/locations', body: {
      'name': name,
      'type': type.apiValue,
      'physicalLocation': physicalLocation,
    }) as Map<String, dynamic>;
    return StorageLocation.fromJson(json);
  }

  /// `PATCH /stock/locations/{id}` — **alleen meegegeven velden**
  /// worden bijgewerkt (contract §6); `null`-velden worden niet
  /// verstuurd.
  Future<StorageLocation> update(
    String locationId, {
    String? name,
    StorageLocationType? type,
    String? physicalLocation,
  }) async {
    final json = await _api.call(
      'PATCH',
      '/stock/locations/$locationId',
      body: {
        'name': ?name,
        'type': ?type?.apiValue,
        'physicalLocation': ?physicalLocation,
      },
    ) as Map<String, dynamic>;
    return StorageLocation.fromJson(json);
  }

  /// `DELETE /stock/locations/{id}` — alleen als leeg, anders `409`.
  Future<void> remove(String locationId) async {
    await _api.call('DELETE', '/stock/locations/$locationId');
  }
}
