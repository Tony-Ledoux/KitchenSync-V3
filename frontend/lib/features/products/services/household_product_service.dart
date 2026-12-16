import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/cache_config.dart';
import 'package:frontend/core/data/ttl_cache.dart';

import 'package:frontend/features/settings/models/product.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';

/// Huishoud-producten (API.md §4, v0.1.15/16): de CRUD-routes op
/// `scope=household`. Globale (ge-seedde) producten zijn **alleen-lezen**
/// — `PATCH`/`DELETE` op een globaal product geeft `404` (anti-lek).
///
/// De tenant-context (`householdId`) komt uitsluitend uit de
/// gateway-headers (AGENTS.md); de body's hieronder bevatten die nooit.
///
/// De lijst wordt door een **TTL-cache** (standaard 3 min, instelbaar)
/// gedragen om de rate-limited gateway te ontlasten; elke eigen CRUD
/// invalideert die cache én de productpagina's/namen van
/// [ProductCatalogService] (die tonen huishoud-producten mee).
class HouseholdProductService {
  HouseholdProductService(this._api);

  final ApiClient _api;

  /// Eigen productlijst (TTL-cache; leeg bij sessie-eind / TTL-wijziging
  /// via [CacheConfig], en direct na elke eigen CRUD).
  static final TtlCache<List<Product>> _listCache = _registerCache(
      TtlCache<List<Product>>(ttl: () => CacheConfig.ttl));

  static TtlCache<List<Product>> _registerCache(
      TtlCache<List<Product>> cache) {
    CacheConfig.registerCaches(cache.clear);
    return cache;
  }

  /// Na een eigen CRUD: de eigen lijst én de globale/mixed pagina's
  /// (productcatalogus + pickers — die tonen huishoud-producten mee) zijn
  /// verouderd. [renamedId] — alleen bij [update]: de naam kan gewijzigd
  /// zijn. Bij [remove] blijft de opgeslagen naam geldig (API.md §4:
  /// "opgeslagen referenties drijven niet").
  static void _invalidate({String? renamedId}) {
    _listCache.clear();
    ProductCatalogService.invalidateProducts(renamedId: renamedId);
  }

  /// `GET /recipes/products?scope=household` — alle eigen producten
  /// (page 0, size 100 = server-max; een huishouden heeft een beperkt
  /// aantal eigen producten). Soft-gedelete producten zijn uitgesloten.
  ///
  /// [search] = server-side case-insensitieve naam-match (API.md §4);
  /// [categoryId] = categorie-filter (id uit de masterlist —
  /// `Product.category` slaat de categorie-id op, geen slug).
  Future<List<Product>> listHousehold(
      {String? search, String? categoryId}) async {
    final s = (search ?? '').trim();
    final c = (categoryId ?? '').trim();
    final key = 'household|${s.isEmpty ? '-' : s}|${c.isEmpty ? '-' : c}|-|-';
    final cached = _listCache.get(key);
    if (cached != null) return cached;
    final params = <String, String>{
      'scope': 'household',
      'page': '0',
      'size': '100',
    };
    if (s.isNotEmpty) params['search'] = s;
    if (c.isNotEmpty) params['category'] = c;
    final query = Uri(queryParameters: params).query;
    final json = await _api.call('GET', '/recipes/products?$query');
    final page =
        json is Map<String, dynamic> ? json : const <String, dynamic>{};
    final list = (page['content'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(Product.fromJson)
        .toList();
    _listCache.put(key, list);
    return list;
  }

  /// `POST /recipes/products` — nieuw huishoud-eigen product.
  /// `storage` met lege `closed`/`open`-mappen = "geen regels, alleen
  /// voorkeur" — geldig per contract (`preferred` is verplicht).
  /// [units] = verpakkingsvarianten met conversie naar de basis-eenheid
  /// (API.md §4); leeg = géén varianten.
  /// Onbekende `category` → `400 VALIDATION_ERROR` (server-check).
  Future<Product> create({
    required String name,
    required String category,
    required String unit,
    List<ProductUnit> units = const [],
    List<String> allergens = const [],
    String? photoRef,
    ProductStorage? storage,
  }) async {
    final json = await _api.call('POST', '/recipes/products', body: {
      'name': name,
      'category': category,
      'unit': unit,
      if (units.isNotEmpty)
        'units': [
          for (final u in units)
            {
              'name': u.name,
              'baseAmount': u.baseAmount,
              'baseUnit': u.baseUnit,
            },
        ],
      if (allergens.isNotEmpty) 'allergens': allergens,
      if (photoRef != null && photoRef.isNotEmpty) 'photoRef': photoRef,
      if (storage != null) 'storage': storage.toJson(),
    }) as Map<String, dynamic>?;
    final product = Product.fromJson(json ?? const {});
    _invalidate(); // het nieuwe product verschijnt in de lijsten/pickers
    return product;
  }

  /// `PATCH /recipes/products/{id}` — het formulier stuurt **alle**
  /// velden expliciet (het bezit de volledige staat van het product):
  /// `allergens: []` = alle wissen, `photoRef: ''` = foto wissen,
  /// `storage` = de nieuwe volledige opslagregels. `units` blijft
  /// ongewijzigd (niet meegegeven — tri-state `null`).
  Future<Product> update(
    String id, {
    required String name,
    required String category,
    required String unit,
    required List<String> allergens,
    String? photoRef,
    required ProductStorage storage,
  }) async {
    final json = await _api.call(
      'PATCH',
      '/recipes/products/$id',
      body: {
        'name': name,
        'category': category,
        'unit': unit,
        'allergens': allergens,
        'photoRef': photoRef ?? '',
        'storage': storage.toJson(),
      },
    ) as Map<String, dynamic>?;
    final product = Product.fromJson(json ?? const {});
    _invalidate(renamedId: id); // naam/veld kan gewijzigd zijn
    return product;
  }

  /// `DELETE /recipes/products/{id}` — **soft-delete** (API.md §4;
  /// opgeslagen referenties — profiel, recepten, voorraad — drijven niet).
  Future<void> remove(String id) async {
    await _api.call('DELETE', '/recipes/products/$id');
    _invalidate(); // het product verdwijnt uit de lijsten/pickers
  }
}
