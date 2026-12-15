import 'dart:async';

import 'package:frontend/core/data/api_client.dart';

import '../models/product.dart';

/// Productcatalogus (API.md §4): paginatie (`page`/`size`, max 100) +
/// **server-side zoek** (`search` = case-insensitieve naam-match over ALLE
/// producten, niet alleen de al-geladen pagina's) + optionele
/// categoriefilter. Voor het profiel (API.md §3, v0.1.16) worden uitsluitend
/// **globale** producten gebruikt — `scope=global` houdt de
/// paginatie-tellers correct (client-side filteren zou die breken).
///
/// Categorieën (`GET /recipes/product-categories`) zijn een vaste
/// masterlist → cache na de eerste ophaling; producten zijn paginabel →
/// geen cache, altijd live (huishoud-producten kunnen wijzigen).
class ProductCatalogService {
  ProductCatalogService(this._api);

  final ApiClient _api;

  /// Pagina-grootte: groot genoeg voor redelijke schroomsnelheid,
  /// klein genoeg voor een nette eerste render (server-max = 100).
  static const int pageSize = 25;

  ProductCategory? _categoryById(String id) =>
      _categories?.where((c) => c.id == id).firstOrNull;

  List<ProductCategory>? _categories;

  /// Categorie-masterlist voor de filter-chips (cache per sessie).
  Future<List<ProductCategory>> listCategories() async {
    final cached = _categories;
    if (cached != null) return cached;
    final list = await _api.call('GET', '/recipes/product-categories')
        as List<dynamic>?;
    _categories = (list ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(ProductCategory.fromJson)
        .toList();
    return _categories!;
  }

  String? categoryName(String id) => _categoryById(id)?.name;

  /// Eén pagina globale producten (page 0-based). [search] wordt door de
  /// server over alle productnamen geëvalueerd — zo vind je ook producten
  /// die nog op een latere pagina staan.
  Future<ProductPage> listGlobalProducts({
    int page = 0,
    String? search,
    String? categoryId,
    int size = pageSize,
  }) {
    final params = <String, String>{
      'scope': 'global',
      'page': '$page',
      'size': '$size',
    };
    final trimmed = search?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      params['search'] = trimmed;
    }
    if (categoryId != null && categoryId.isNotEmpty) {
      params['category'] = categoryId;
    }
    final query = Uri(queryParameters: params).query;
    return _api
        .call('GET', '/recipes/products?$query')
        .then((json) => ProductPage.fromJson(json as Map<String, dynamic>));
  }

  /// De naam van een product-`id` (voor chip-labels). De app is de
  /// consument van de ondoorzichtige product-ids die profielen opslaan
  /// (zelfde conventie als allergenen); deze lookup is best-effort:
  /// een leemte in de cache triggert één directe ophaling, een mislukte
  /// ophaling levert `null` terug (de chip toont dan de id).
  Future<String?> productNameFor(String id) async {
    final cached = _namesById[id];
    if (cached != null) return cached;
    if (_nameFailed.contains(id)) return null;
    try {
      final json = await _api
          .call('GET', '/recipes/products/$id')
          as Map<String, dynamic>?;
      if (json == null) return null;
      final name = (json['name'] as String?) ?? '';
      _namesById[id] = name;
      return name;
    } catch (_) {
      // Product bestaat niet meer / geen toegang — null, geen fout.
      _nameFailed.add(id);
      return null;
    }
  }

  /// De naam van product-`id` [id] (zie [productNameFor]).
  Future<String?> nameFor(String id) => productNameFor(id);

  /// **Deelbare** bulk-naam-lookup (chip-labels op het profielscherm én
  /// de kindprofielen, v0.1.22): eerst één brede ophaling van de globale
  /// catalogus (pagina 0, size 100 — dekt in de praktijk de volledige
  /// lijst), daarna de nog-missende ids één-voor-één. Mislukte lookups
  /// onthouden we in [_nameFailed], zodat geen pagina eindeloos
  /// opnieuw probeert ids die de server niet (meer) kent.
  ///
  /// Retour: `id` → naam, **alleen de opgeloste** ids (onoplosbare ids
  /// ontbreken; de roeper toont dan de id zelf).
  Future<Map<String, String>> namesFor(Iterable<String> ids) async {
    final wanted =
        ids.where((id) => _namesById[id] == null).toList();
    if (wanted.isNotEmpty) {
      try {
        final page = await listGlobalProducts(page: 0, size: 100);
        for (final p in page.content) {
          _namesById[p.id] = p.name;
        }
      } catch (_) {
        // Nét-fout: de brede ophaling slaat falen → per-id fallback
        // hieronder (of onoplosbaar → de chip toont de id).
      }
      final missing =
          wanted.where((id) => _namesById[id] == null).toList();
      await Future.wait(missing.map((id) => productNameFor(id)));
    }
    return {
      for (final id in ids)
        if (_namesById[id] != null) id: _namesById[id]!,
    };
  }

  final Map<String, String> _namesById = {};
  final Set<String> _nameFailed = {};
}
