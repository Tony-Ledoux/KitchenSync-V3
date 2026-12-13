import 'package:frontend/core/data/api_client.dart';

import '../models/allergen_master.dart';

/// Allergen-masterlist (API.md §4): `GET /recipes/allergens` — de
/// bron voor de allergen-dropdowns in het profiel. De lijst is vast
/// (EU-14, ge-seed), dus de service cacheert na de eerste ophaling
/// per sessie; een nieuwe instantie haalt opnieuw op.
class AllergenMasterService {
  AllergenMasterService(this._api);

  final ApiClient _api;

  List<AllergenMaster>? _cache;

  /// De volledige masterlist `[{id, name, examples[]}]`, in de
  /// catalogusvolgorde (EU-14).
  Future<List<AllergenMaster>> listAllergens() async {
    final cached = _cache;
    if (cached != null) return cached;

    final list = await _api.call('GET', '/recipes/allergens') as List<dynamic>?;
    _cache = (list ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(AllergenMaster.fromJson)
        .toList();
    return _cache!;
  }
}
