import 'dart:async';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/cache_config.dart';
import 'package:frontend/core/data/ttl_cache.dart';

import '../models/product.dart';

/// Productcatalogus (API.md §4): paginatie (`page`/`size`, max 100) +
/// **server-side zoek** (`search` = case-insensitieve naam-match over ALLE
/// producten, niet alleen de al-geladen pagina's) + optionele
/// categoriefilter. Voor het profiel (API.md §3, v0.1.16) worden uitsluitend
/// **globale** producten gebruikt — `scope=global` houdt de
/// paginatie-tellers correct (client-side filteren zou die breken).
///
/// Categorieën (`GET /recipes/product-categories`) zijn een vaste
/// masterlist → cache na de eerste ophaling. Producten en naam-lookups
/// lopen door een **TTL-cache** (standaard 3 min, instelbaar op het
/// instellingscherm; [CacheConfig]) om de rate-limited gateway te ontlasten:
/// een eigen product-CRUD invalideert de caches direct ([invalidateProducts]),
/// en logout/huishoudenswissel leegt ze.
class ProductCatalogService {
  ProductCatalogService(this._api);

  final ApiClient _api;

  /// Pagina-grootte: groot genoeg voor redelijke schroomsnelheid,
  /// klein genoeg voor een nette eerste render (server-max = 100).
  static const int pageSize = 25;

  // ── Caches (TTL; leeg bij sessie-eind / TTL-wijziging) ─────────────────

  /// Naam per product-id (chip-labels, ingrediënt-rijen). TTL-cache:
  /// verlopen invoer wordt ververst; een eigen wijziging invalideert direct.
  static final TtlCache<String> _nameCache = _registerCache(
      TtlCache<String>(ttl: () => CacheConfig.ttl));

  /// Product-pagina's (global/mixed — pickers, catalogus-segment,
  /// naam-lookup). TTL-cache op (scope, pagina, grootte, zoek, categorie).
  static final TtlCache<ProductPage> _pageCache = _registerCache(
      TtlCache<ProductPage>(ttl: () => CacheConfig.ttl));

  /// Allergenen per product-id (de EU-14-slugs van het product —
  /// bron voor de "Allergenen"-sectie op het receptdetail-scherm).
  /// Zelfde TTL-beleid als [_nameCache].
  static final TtlCache<List<String>> _allergenCache = _registerCache(
      TtlCache<List<String>>(ttl: () => CacheConfig.ttl));

  /// Mislukte per-id ophalingen (id → moment van laatste mislukking).
  /// **Tijdgebonden** memo ([failedRetryAfter]): een eenmalige 429/5xx
  /// (rate-limiet) of timeout mag géén UUID-labels voor de rest van de
  /// sessie geven — na het venster probeert de volgende ophaling het
  /// opnieuw. (Een echt 404 kost dan één extra request; dat is goedkoop.)
  static final Map<String, DateTime> _lookupFailedAt = _registerMap(
      <String, DateTime>{});

  /// Zo lang een mislukte lookup onthouden wordt vóór een nieuwe poging
  /// (variabel voor tests: `Duration.zero` = onmiddellijk opnieuw).
  static Duration failedRetryAfter = Duration(seconds: 60);

  /// In-flight per-id ophalingen: concurrente lookups (naam én
  /// allergenen, "Mijn recepten" én "Catalogus") delen **één**
  /// `GET /recipes/products/{id}` i.p.v. de rate-limited gateway te
  /// overladen.
  static final Map<String, Future<(String?, List<String>?)>> _inFlight = {};

  /// In-flight brede globale ophaling (pagina 0, size 100) — de
  /// gedeelde eerste stap van [namesFor] en [allergensFor].
  static Future<ProductPage>? _broadInFlight;

  static TtlCache<V> _registerCache<V>(TtlCache<V> cache) {
    CacheConfig.registerCaches(cache.clear);
    return cache;
  }

  static Map<String, DateTime> _registerMap(Map<String, DateTime> map) {
    CacheConfig.registerCaches(map.clear);
    return map;
  }

  /// Staat [id] in de mislukking-memo (en is het venster nog open)?
  static bool _lookupFailed(String id) {
    final at = _lookupFailedAt[id];
    return at != null &&
        at.isAfter(DateTime.now().subtract(failedRetryAfter));
  }

  static void _markLookupFailed(String id) =>
      _lookupFailedAt[id] = DateTime.now();

  /// Invalidatie na een **eigen** product-wijziging (CRUD in
  /// `HouseholdProductService`): alle product-pagina's zijn verouderd (de
  /// mixed-pagina toont huishoud-producten mee). [renamedId] — alleen bij
  /// een update: de naam van dat product kan gewijzigd zijn → verversen.
  /// Bij een **verwijdering** blijft de opgeslagen naam geldig (API.md §4:
  /// "opgeslagen referenties drijven niet") — recepten tonen de naam door
  /// i.p.v. de product-id.
  static void invalidateProducts({String? renamedId}) {
    _pageCache.clear();
    if (renamedId != null) {
      _nameCache.invalidate(renamedId);
      _allergenCache.invalidate(renamedId);
      _lookupFailedAt.remove(renamedId);
    }
  }

  /// Cache-sleutel per unieke (scope, pagina, grootte, zoekterm,
  /// categorie)-combinatie.
  static String _pageKey({
    required String scope,
    int page = 0,
    String? search,
    String? categoryId,
    int size = pageSize,
  }) {
    final s = (search ?? '').trim();
    final c = (categoryId ?? '').trim();
    return '$scope|$page|$size|${s.isEmpty ? '-' : s}|${c.isEmpty ? '-' : c}';
  }

  ProductCategory? _categoryById(String id) =>
      _categories?.where((c) => c.id == id).firstOrNull;

  List<ProductCategory>? _categories;

  /// Categorie-masterlist voor de filter-dropdowns (cache per sessie).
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
  }) async {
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
    final key = _pageKey(
      scope: 'global',
      page: page,
      search: search,
      categoryId: categoryId,
      size: size,
    );
    final cached = _pageCache.get(key);
    if (cached != null) return cached;
    return _api
        .call('GET', '/recipes/products?$query')
        .then((json) {
          final pageData = ProductPage.fromJson(json as Map<String, dynamic>);
          _pageCache.put(key, pageData);
          return pageData;
        });
  }

  /// Eén pagina **globale + eigen huishoud-producten** (page 0-based) —
  /// `GET /recipes/products` **zonder** `scope`: de server levert de
  /// globale (ge-seedde) producten én die van het eigen huishouden
  /// (andermans blijft uit — tenancy, API.md §4). Voor pickers waarin
  /// beide bronnen samengaan (bv. de ingrediënt-picker op recepten).
  /// [search] wordt server-side over alle productnamen geëvalueerd.
  /// [scope] (`global` of `household`, API.md §4): zonder = beide samen;
  /// `household` = alleen de eigen huishoud-producten (de globale
  /// catalogus wordt server-side weggefilterd — paginatie correct).
  Future<ProductPage> listProducts({
    int page = 0,
    String? search,
    String? categoryId,
    String? scope,
    int size = pageSize,
  }) async {
    final params = <String, String>{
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
    final trimmedScope = scope?.trim();
    if (trimmedScope != null && trimmedScope.isNotEmpty) {
      params['scope'] = trimmedScope;
    }
    final query = Uri(queryParameters: params).query;
    final key = _pageKey(
      scope: trimmedScope ?? 'mixed',
      page: page,
      search: search,
      categoryId: categoryId,
      size: size,
    );
    final cached = _pageCache.get(key);
    if (cached != null) return cached;
    return _api
        .call('GET', '/recipes/products?$query')
        .then((json) {
          final pageData = ProductPage.fromJson(json as Map<String, dynamic>);
          _pageCache.put(key, pageData);
          return pageData;
        });
  }

  /// De (naam, allergenen) van product-`id` [id] — **één**
  /// `GET /recipes/products/{id}`, gedeeld door de naam- én de
  /// allergen-lookup. `null`-velden = de server kent het product niet
  /// (404) of de call mislukte (→ tijdgebonden mislukking-memo).
  /// Gooit nooit; concurrente calls voor dezelfde id delen één request.
  Future<(String?, List<String>?)> _fetchProductOnce(String id) async {
    final inFlight = _inFlight[id];
    if (inFlight != null) return inFlight;
    final f = _fetchProduct(id);
    _inFlight[id] = f;
    // _fetchProduct gooit niet → de dan/whenComplete-keten is
    // foutvrij en de in-flight-invoer verdwijnt na afloop.
    unawaited(f.then((_) {}, onError: (_) {}).whenComplete(
        () => _inFlight.remove(id)));
    return f;
  }

  Future<(String?, List<String>?)> _fetchProduct(String id) async {
    try {
      final json = await _api
          .call('GET', '/recipes/products/$id')
          as Map<String, dynamic>?;
      if (json == null) return (null, null);
      final name = (json['name'] as String?) ?? '';
      final allergens = (json['allergens'] as List<dynamic>? ??
              const <dynamic>[])
          .whereType<String>()
          .toList();
      return (name, allergens);
    } catch (_) {
      // 404 (product verdwenen) óf nétfout (429/5xx/timeout):
      // tijdgebonden memo → na [failedRetryAfter] opnieuw proberen.
      _markLookupFailed(id);
      return (null, null);
    }
  }

  /// Vult de caches uit een opgehaald product (no-op bij "cache uit").
  void _storeProduct(String id, (String?, List<String>?) fetched) {
    if (fetched.$1 != null) _nameCache.put(id, fetched.$1!);
    if (fetched.$2 != null) _allergenCache.put(id, fetched.$2!);
  }

  /// De naam van een product-`id` (voor chip-labels). De app is de
  /// consument van de ondoorzichtige product-ids die profielen opslaan
  /// (zelfde conventie als allergenen); deze lookup is best-effort:
  /// een leemte in de cache triggert één directe ophaling, een mislukte
  /// ophaling levert `null` terug (de chip toont dan de id) — en na
  /// [failedRetryAfter] wordt automatisch opnieuw geprobeerd.
  Future<String?> productNameFor(String id) async {
    final cached = _nameCache.get(id);
    if (cached != null) return cached;
    if (_lookupFailed(id)) return null;
    final fetched = await _fetchProductOnce(id);
    _storeProduct(id, fetched);
    return fetched.$1;
  }

  /// De naam van product-`id` [id] (zie [productNameFor]).
  Future<String?> nameFor(String id) => productNameFor(id);

  /// **Deelbare** brede globale ophaling (pagina 0, size 100 — dekt in
  /// de praktijk de volledige catalogus): vult **beide** caches
  /// (namen én allergenen). In-flight deduplicatie: [namesFor] én
  /// [allergensFor] op hetzelfde moment = **één** request.
  Future<ProductPage> _broadGlobal() {
    final inFlight = _broadInFlight;
    if (inFlight != null) return inFlight;
    final f = listGlobalProducts(page: 0, size: 100);
    _broadInFlight = f;
    unawaited(f.then((_) {}, onError: (_) {}).whenComplete(
        () => _broadInFlight = null));
    return f;
  }

  /// Vult de (naam-, allergenen-)caches uit een brede pagina.
  void _storePage(ProductPage page) {
    for (final p in page.content) {
      _nameCache.put(p.id, p.name);
      _allergenCache.put(p.id, p.allergens);
    }
  }

  /// **Deelbare** bulk-naam-lookup (chip-labels op het profielscherm én
  /// de kindprofielen, v0.1.22): eerst één brede ophaling van de globale
  /// catalogus, daarna de nog-missende ids één-voor-één. Mislukte
  /// lookups onthouden we [failedRetryAfter], daarna opnieuw — een
  /// eenmalige nétfout geeft géén sessie-lange UUID-labels.
  ///
  /// Retour: `id` → naam, **alleen de opgeloste** ids (onoplosbare ids
  /// ontbreken; de roeper toont dan de id zelf). Werkt óók met de
  /// cache uit (TTL `Duration.zero`): de retour komt dan rechtstreeks
  /// uit de ophaling.
  Future<Map<String, String>> namesFor(Iterable<String> ids) async {
    final resolved = <String, String>{
      for (final id in ids)
        if (_nameCache.get(id) != null) id: _nameCache.get(id)!,
    };
    final missing = ids.where((id) => resolved[id] == null).toList();
    if (missing.isNotEmpty) {
      try {
        final page = await _broadGlobal();
        _storePage(page);
        // rechtstreeks uit de pagina (werkt óók met de cache uit):
        final fromPage = {for (final p in page.content) p.id: p.name};
        for (final id in missing) {
          final name = fromPage[id];
          if (name != null) resolved[id] = name;
        }
      } catch (_) {
        // Nét-fout: per-id fallback hieronder (of onoplosbaar).
      }
      final still = missing.where((id) => resolved[id] == null).toList();
      if (still.isNotEmpty) {
        await Future.wait(still.map((id) async {
          final name = await productNameFor(id);
          if (name != null) resolved[id] = name;
        }));
      }
    }
    return {
      for (final id in ids)
        if (resolved[id] != null) id: resolved[id]!,
    };
  }

  /// De allergenen (EU-14-slugs) van product-`id` [id] (best-effort;
  /// `null` als het product niet (meer) op te lossen is) — gedeeld met
  /// [productNameFor] (één request, twee caches).
  Future<List<String>?> _allergensForId(String id) async {
    final cached = _allergenCache.get(id);
    if (cached != null) return cached;
    if (_lookupFailed(id)) return null;
    final fetched = await _fetchProductOnce(id);
    _storeProduct(id, fetched);
    return fetched.$2;
  }

  /// **Deelbare** bulk-allergen-lookup (receptdetail: de unie over alle
  /// ingrediënten). Zelfde strategie als [namesFor]: eerst één brede
  /// ophaling van de globale catalogus, daarna de nog-missende ids
  /// één-voor-één (elk gedeeld met de naam-lookup).
  ///
  /// Retour: `id` → allergenen-slugs, **alleen de opgeloste** ids
  /// (onoplosbare ids ontbreken).
  Future<Map<String, List<String>>> allergensFor(Iterable<String> ids) async {
    final resolved = <String, List<String>>{
      for (final id in ids)
        if (_allergenCache.get(id) != null) id: _allergenCache.get(id)!,
    };
    final missing = ids.where((id) => resolved[id] == null).toList();
    if (missing.isNotEmpty) {
      try {
        final page = await _broadGlobal();
        _storePage(page);
        // rechtstreeks uit de pagina (werkt óók met de cache uit):
        final fromPage = {for (final p in page.content) p.id: p.allergens};
        for (final id in missing) {
          final allergens = fromPage[id];
          if (allergens != null) resolved[id] = allergens;
        }
      } catch (_) {
        // Nét-fout: per-id fallback hieronder (of onoplosbaar).
      }
      final still = missing.where((id) => resolved[id] == null).toList();
      if (still.isNotEmpty) {
        await Future.wait(still.map((id) async {
          final allergens = await _allergensForId(id);
          if (allergens != null) resolved[id] = allergens;
        }));
      }
    }
    return {
      for (final id in ids)
        if (resolved[id] != null) id: resolved[id]!,
    };
  }
}
