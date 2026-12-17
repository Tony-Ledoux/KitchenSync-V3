import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/cache_config.dart';
import 'package:frontend/core/data/ttl_cache.dart';

import '../models/recipe.dart';
import '../models/recipe_rating.dart';

/// Recepten (API.md §4): huishoud-recepten (CRUD) + de globale
/// receptencatalogus (alleen-lezen; sinds v0.1.31 géén fork meer) + de
/// foto-galerij (refs naar de file-service, scope `recipes`).
///
/// De tenant-context (`householdId`) komt uitsluitend uit de
/// gateway-headers (AGENTS.md) — geen enkele body hieronder bevat die.
///
/// **Schrijf-pad voor de galerij** is uitsluitend [updatePhotos]
/// (`PUT /recipes/{id}/photos` = volledige vervanging); de foto's zelf
/// worden vóóraf geüpload via de file-service (API.md §7,
/// scope `recipes`).
class RecipeService {
  RecipeService(this._api);

  final ApiClient _api;

  /// Beide receptenlijsten (eigen + catalogus) in één **TTL-cache**
  /// (standaard 3 min, instelbaar; [CacheConfig]) — de gateway is
  /// rate-limited en de tab-pagina's haalden anders bij elke wissel
  /// opnieuw op. Elke eigen CRUD-instructie invalideert de cache direct
  /// ([invalidateRecipes]); logout/huishoudenswissel leegt hem via
  /// `SessionState`.
  static final TtlCache<List<Recipe>> _listCache = _registerCache(
      TtlCache<List<Recipe>>(ttl: () => CacheConfig.ttl));

  static TtlCache<List<Recipe>> _registerCache(
      TtlCache<List<Recipe>> cache) {
    CacheConfig.registerCaches(cache.clear);
    return cache;
  }

  /// Na een eigen recept-wijziging: eigen lijst én catalogus verversen
  /// (de catalogus tonen we liever vers). De cache dekt beide queries,
  /// één `clear()` volstaat.
  static void invalidateRecipes() => _listCache.clear();

  /// `GET /recipes?search=&category=&sort=` — alle eigen huishoud-recepten
  /// (page 0, size 100 = server-max; een huishouden heeft een beperkt
  /// aantal recepten). `category` = recept-categorie-slug (API.md §4,
  /// v0.1.26: `hoofdmaaltijd|snack|dessert|drank|andere`); `sort` =
  /// `name|createdAt|updatedAt`, optioneel met `-` prefix voor dalend
  /// (server-side, API.md §4).
  Future<List<Recipe>> listHousehold(
      {String? search, String? category, String? sort}) async {
    final key = 'household|${_keyPart(search)}|${_keyPart(category)}'
        '|${_keyPart(sort)}';
    final cached = _listCache.get(key);
    if (cached != null) return cached;
    final params = <String, String>{'page': '0', 'size': '100'};
    final s = search?.trim();
    if (s != null && s.isNotEmpty) params['search'] = s;
    final c = category?.trim();
    if (c != null && c.isNotEmpty) params['category'] = c;
    final o = sort?.trim();
    if (o != null && o.isNotEmpty) params['sort'] = o;
    final json =
        await _api.call('GET', '/recipes?${Uri(queryParameters: params).query}');
    final list = _recipes(json);
    _listCache.put(key, list);
    return list;
  }

  /// `GET /recipes/catalog?search=&category=` — de globale
  /// receptencatalogus (auth-only; alle leden zien dezelfde lijst).
  /// `category` = recept-categorie-slug (API.md §4, v0.1.26).
  Future<List<Recipe>> catalog({String? search, String? category}) async {
    final key = 'catalog|${_keyPart(search)}|${_keyPart(category)}';
    final cached = _listCache.get(key);
    if (cached != null) return cached;
    final params = <String, String>{'page': '0', 'size': '100'};
    final s = search?.trim();
    if (s != null && s.isNotEmpty) params['search'] = s;
    final c = category?.trim();
    if (c != null && c.isNotEmpty) params['category'] = c;
    final json = await _api
        .call('GET', '/recipes/catalog?${Uri(queryParameters: params).query}');
    final list = _recipes(json);
    _listCache.put(key, list);
    return list;
  }

  /// Cache-sleutel-fragment: `null`/leeg → `-` (één enkele sleutel voor
  /// "geen filter").
  static String _keyPart(String? value) {
    final v = value?.trim();
    return (v == null || v.isEmpty) ? '-' : v;
  }

  List<Recipe> _recipes(Object? json) {
    final page =
        json is Map<String, dynamic> ? json : const <String, dynamic>{};
    return (page['content'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(Recipe.fromJson)
        .toList();
  }

  /// `POST /recipes` — nieuw huishoud-eigen recept. De foto-galerij zit
  /// **niet** in deze call (API.md §4: één schrijf-pad via
  /// [updatePhotos]); [prepMinutes]/[cookMinutes] = `null` bij afwezig;
  /// [category] = recept-categorie-slug (API.md §4, v0.1.26) of `null`.
  Future<Recipe> create({
    required String name,
    String? description,
    String? category,
    List<RecipeIngredient> ingredients = const [],
    List<String> steps = const [],
    required int portions,
    int? prepMinutes,
    int? cookMinutes,
  }) async {
    final json = await _api.call('POST', '/recipes', body: {
      'name': name,
      'description': description,
      'category': category,
      'ingredients': _ingredientBodies(ingredients),
      'steps': steps,
      'portions': portions,
      'prepMinutes': prepMinutes,
      'cookMinutes': cookMinutes,
    }) as Map<String, dynamic>?;
    final recipe = Recipe.fromJson(json ?? const {});
    invalidateRecipes(); // het nieuwe recept verschijnt in "mijn recepten"
    return recipe;
  }

  /// `PATCH /recipes/{id}` — het formulier stuurt **alle** velden
  /// expliciet (het bezit de volledige staat van het recept), dus de
  /// tri-state-conventie (API.md §4) reduceert tot: `description: ''` =
  /// wissen, lege [ingredients]/[steps] = wissen alle, [prepMinutes]/
  /// [cookMinutes] = `0` = wissen. [category]: `null` = ongewijzigd
  /// (server-side), `''` = wissen, anders de nieuwe slug.
  Future<Recipe> update(
    String id, {
    required String name,
    required String description,
    String? category,
    required List<RecipeIngredient> ingredients,
    required List<String> steps,
    required int portions,
    required int prepMinutes,
    required int cookMinutes,
  }) async {
    final json = await _api.call(
      'PATCH',
      '/recipes/$id',
      body: {
        'name': name,
        'description': description,
        'category': category,
        'ingredients': _ingredientBodies(ingredients),
        'steps': steps,
        'portions': portions,
        'prepMinutes': prepMinutes,
        'cookMinutes': cookMinutes,
      },
    ) as Map<String, dynamic>?;
    final recipe = Recipe.fromJson(json ?? const {});
    invalidateRecipes(); // naam/inhoud/foto's kunnen gewijzigd zijn
    return recipe;
  }

  /// `DELETE /recipes/{id}` — **hard-delete** (API.md §4 kent géén
  /// soft-delete-flag voor recepten); de foto's blijven in de
  /// file-storage staan tot GC.
  Future<void> remove(String id) async {
    await _api.call('DELETE', '/recipes/$id');
    invalidateRecipes(); // het recept verdwijnt uit "mijn recepten"
  }

  /// `PUT /recipes/{id}/photos` — **volledige** vervanging van de
  /// galerij. [mainPhotoRef] moet één van [photoRefs] zijn (server-check,
  /// `400 VALIDATION_ERROR`); `null` = géén hoofd-foto.
  Future<Recipe> updatePhotos(
    String id, {
    required List<String> photoRefs,
    String? mainPhotoRef,
  }) async {
    final json = await _api.call(
      'PUT',
      '/recipes/$id/photos',
      body: {
        'photoRefs': photoRefs,
        'mainPhotoRef': mainPhotoRef,
      },
    ) as Map<String, dynamic>?;
    final recipe = Recipe.fromJson(json ?? const {});
    invalidateRecipes(); // de foto-galerij van het recept is vervangen
    return recipe;
  }

  // ── Ratings (API.md §4, v0.1.31) ─────────────────────────────────────
  // Huishoudens-ratings op recepten (eigen én catalogus). De tenant-context
  // komt uitsluitend uit de gateway-headers; [forProfileId] in de body is
  // alleen het profiel (kindprofiel-id) vóór wie gerateerd wordt.

  /// `POST /recipes/{id}/ratings` — rating zetten of bijwerken (upsert per
  /// huishouden + recept + profiel). [value] = 1..5 sterren; [comment]
  /// optioneel (leeg/`null` = geen opmerking); [forProfileId] = kindprofiel-id
  /// (ouder rateert vóór het kind) of `null` = vóór de aanroeper zelf.
  Future<RecipeRating> rateRecipe(
    String recipeId, {
    required int value,
    String? comment,
    String? forProfileId,
  }) async {
    final trimmed = comment?.trim();
    final json = await _api.call('POST', '/recipes/$recipeId/ratings', body: {
      'value': value,
      'comment': (trimmed == null || trimmed.isEmpty) ? null : trimmed,
      'forProfileId': forProfileId,
    }) as Map<String, dynamic>?;
    return RecipeRating.fromJson(json ?? const {});
  }

  /// `GET /recipes/{id}/ratings` — alle ratings van dit recept in het
  /// huishouden (één per profiel: jezelf + de kinderen).
  Future<List<RecipeRating>> recipeRatings(String recipeId) async {
    final json = await _api.call('GET', '/recipes/$recipeId/ratings');
    final list = json is List<dynamic> ? json : const <dynamic>[];
    return list
        .whereType<Map<String, dynamic>>()
        .map(RecipeRating.fromJson)
        .toList();
  }

  /// `GET /recipes/{id}/ratings/average` — gemiddelde (1 decimaal) + aantal
  /// ratings in het huishouden; `average == 0` = nog niemand heeft gerateerd.
  Future<RatingAverage> recipeRatingAverage(String recipeId) async {
    final json = await _api.call('GET', '/recipes/$recipeId/ratings/average')
        as Map<String, dynamic>?;
    return RatingAverage.fromJson(json ?? const {});
  }

  /// `DELETE /recipes/{id}/ratings` (204) — de rating van [profileId]
  /// (kindprofiel-id = namens dat kind, anders de eigen) wissen;
  /// niet-bestaand → `404`.
  Future<void> deleteRecipeRating(String recipeId,
      {required String profileId}) async {
    await _api.call(
      'DELETE',
      '/recipes/$recipeId/ratings?profileId=${Uri.encodeQueryComponent(profileId)}',
    );
  }

  List<Map<String, dynamic>> _ingredientBodies(List<RecipeIngredient> items) =>
      [
        for (final i in items)
          {
            'productId': i.productId,
            'customName': i.customName,
            'quantity': i.quantity,
            'unit': i.unit,
          },
      ];
}
