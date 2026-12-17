import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/cache_config.dart';
import 'package:frontend/core/data/ttl_cache.dart';
import 'package:frontend/core/data/token_backend.dart';
import 'package:frontend/core/data/token_store.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/products/services/household_product_service.dart';
import 'package:frontend/features/recipes/services/recipe_service.dart';
import 'package:frontend/features/settings/models/product.dart';
import 'package:frontend/features/settings/models/storage_location.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';
import 'package:frontend/features/settings/widgets/sections/general_section.dart';

/// Tests voor de data-cache (rate-limited gateway ontlasten):
/// - [TtlCache]: put/get, verlopen (ingedeelde klok), invalidate,
///   clear, TTL=0 = uit;
/// - services: naam-lookups en product-/receptlijsten worden binnen
///   de TTL niet opnieuw opgehaald;
/// - invalidatie na eigen CRUD (product verwijderen/wijzigen, recept
///   aanmaken/wijzigen/verwijderen) vordert direct;
/// - sessie-eind of huishoudenswissel leegt alle caches (SessionState);
/// - TTL-instelling: bewaren + laden (in-memory prefs), validatie,
///   en de "Algemeen"-tile op het instellingscherm.
http.Response _json(int status, Object body) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

Map<String, dynamic> _productJson(
  String id,
  String name, {
  bool global = true,
}) {
  return {
    'id': id,
    'global': global,
    'name': name,
    'category': 'groente',
    'unit': 'gram',
  };
}

Map<String, dynamic> _productPage(List<Map<String, dynamic>> content) {
  return {
    'content': content,
    'totalElements': content.length,
    'totalPages': 1,
    'page': 0,
    'size': content.isEmpty ? 100 : content.length,
  };
}

Map<String, dynamic> _recipeJson(String id) {
  return {
    'id': id,
    'global': false,
    'householdId': 'hh1',
    'name': 'Recept $id',
    'description': null,
    'photoRefs': <Map<String, dynamic>>[],
    'mainPhotoRef': null,
    'ingredients': <Map<String, dynamic>>[],
    'steps': <String>['Een stap.'],
    'portions': 2,
    'prepMinutes': 10,
    'cookMinutes': null,
  };
}

/// Valse gateway die alle product- en recept-endpoints dekt en per
/// pad het aantal calls telt.
class _FakeGateway {
  _FakeGateway(this.client);

  final http.Client client;

  final Map<String, int> counts = {};

  void bump(String key) =>
      counts.update(key, (v) => v + 1, ifAbsent: () => 1);

  int calls(String key) => counts[key] ?? 0;
}

_FakeGateway _gateway() {
  late _FakeGateway gw;

  /// Naam van p1 — de PATCH verandert die (stateful fake), zodat de
  /// "naam verversen na eigen wijziging"-test de nieuwe naam ziet.
  var p1Name = 'Kip';

  final client = MockClient((request) async {
    final path = request.url.path;
    final method = request.method;
    if (method == 'GET' && path == '/recipes/products') {
      gw.bump('products');
      return _json(
          200,
          _productPage([
            _productJson('p1', p1Name),
            _productJson('p2', 'Rijst'),
          ]));
    }
    if (method == 'GET' && path == '/recipes/products/p1') {
      gw.bump('productById');
      return _json(200, _productJson('p1', p1Name));
    }
    if (method == 'POST' && path == '/recipes/products') {
      return _json(201, _productJson('p9', 'Nieuw', global: false));
    }
    if (method == 'PATCH' && path == '/recipes/products/p1') {
      // Naam gewijzigd → de cache moet dit direct verversen.
      p1Name = 'Kipfilet';
      return _json(200, _productJson('p1', p1Name, global: false));
    }
    if (method == 'DELETE' && path == '/recipes/products/p1') {
      return http.Response('', 204);
    }
    if (method == 'GET' && path == '/recipes') {
      gw.bump('recipeList');
      return _json(200, _productPage([_recipeJson('r1')]));
    }
    if (method == 'GET' && path == '/recipes/catalog') {
      gw.bump('recipeList');
      return _json(200, _productPage([_recipeJson('g1')]));
    }
    if (method == 'PATCH' && path == '/recipes/r1') {
      return _json(200, _recipeJson('r1'));
    }
    return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
  });

  gw = _FakeGateway(client);
  return gw;
}

ApiClient _api(http.Client client) =>
    ApiClient(client: client, store: TokenStore(InMemoryTokenBackend()));

User _user() => User(id: 'u1', email: 'tony@voorbeeld.be');

LoginResult _session(String householdId) => LoginResult(
      user: _user(),
      households: [
        Household(
          id: householdId,
          name: 'Huis $householdId',
          role: HouseholdRole.owner,
          isCurrent: true,
        ),
      ],
    );

void main() {
  group('TtlCache', () {
    late DateTime now;

    setUp(() => now = DateTime(2026));

    test('put/get binnen de TTL', () {
      final cache = TtlCache<String>(clock: () => now);
      cache.put('k', 'v');
      expect(cache.get('k'), 'v');
    });

    test('verlopen na de TTL (ingedeelde klok)', () {
      final cache = TtlCache<String>(clock: () => now);
      cache.put('k', 'v');
      now = now.add(const Duration(minutes: 4));
      expect(cache.get('k'), isNull);
    });

    test('invalidate verwijdert één invoer', () {
      final cache = TtlCache<String>(clock: () => now);
      cache.put('a', '1');
      cache.put('b', '2');
      cache.invalidate('a');
      expect(cache.get('a'), isNull);
      expect(cache.get('b'), '2');
    });

    test('clear leegt de cache', () {
      final cache = TtlCache<String>(clock: () => now);
      cache.put('a', '1');
      cache.clear();
      expect(cache.get('a'), isNull);
    });

    test('TTL = 0 → cache uit (niets wordt bewaard)', () {
      final cache = TtlCache<String>(ttl: () => Duration.zero, clock: () => now);
      cache.put('k', 'v');
      expect(cache.get('k'), isNull);
    });

    test('TTL-wijziging geldt voor nieuwe put (levende waarde)', () {
      var ttl = const Duration(minutes: 1);
      final cache = TtlCache<String>(ttl: () => ttl, clock: () => now);
      ttl = Duration.zero; // gebruiker zet "uit" in de instellingen
      cache.put('k', 'v');
      expect(cache.get('k'), isNull);
    });
  });

  group('services (TTL + invalidatie)', () {
    late _FakeGateway gw;
    late ProductCatalogService catalog;
    late HouseholdProductService products;
    late RecipeService recipes;

    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      CacheConfig.resetForTests(); // leegt ook alle (re)gistreerde caches
      gw = _gateway();
      catalog = ProductCatalogService(_api(gw.client));
      products = HouseholdProductService(_api(gw.client));
      recipes = RecipeService(_api(gw.client));
    });

    tearDown(() {
      SharedPreferencesAsyncPlatform.instance = null;
      CacheConfig.resetForTests();
    });

    test('naam-lookup: binnen de TTL geen nieuwe calls', () async {
      final first = await catalog.namesFor(['p1', 'p2']);
      expect(first, {'p1': 'Kip', 'p2': 'Rijst'});
      expect(gw.calls('products'), 1); // één brede ophaling

      final second = await catalog.namesFor(['p1', 'p2']);
      expect(second, {'p1': 'Kip', 'p2': 'Rijst'});
      expect(gw.calls('products'), 1, reason: 'tweede keer volledig uit cache');
    });

    test('product-pagina: cache per query, ververst na TTL-expiry', () async {
      await catalog.listGlobalProducts(page: 0, size: 100);
      await catalog.listGlobalProducts(page: 0, size: 100);
      expect(gw.calls('products'), 1);

      // Anderszoekterm = andere (eveneens gecachte) query.
      await catalog.listGlobalProducts(page: 0, size: 100, search: 'kip');
      expect(gw.calls('products'), 2);

      // Caches leeg (zoals bij TTL-expiry / sessie-eind) → opnieuw ophalen.
      // (De echte TTL-expiry is gedekt in de TtlCache-group met de
      // ingedeelde klok.)
      CacheConfig.clearCaches();
      await catalog.listGlobalProducts(page: 0, size: 100);
      expect(gw.calls('products'), 3);
    });

    test('eigen product-verwijdering invalideert de lijsten', () async {
      final first = await products.listHousehold();
      expect(first, isNotEmpty);
      await products.listHousehold();
      expect(gw.calls('products'), 1);

      await products.remove('p1');
      await products.listHousehold();
      expect(gw.calls('products'), 2,
          reason: 'na eigen delete moet de lijst live');
    });

    test('product-wijziging vordert de naam van dat product', () async {
      expect(await catalog.nameFor('p1'), 'Kip');
      expect(gw.calls('productById'), 1);

      await catalog.nameFor('p1');
      expect(gw.calls('productById'), 1, reason: 'naam is gecacht');

      await products.update(
        'p1',
        name: 'Kipfilet',
        category: 'vlees',
        unit: 'gram',
        allergens: const [],
        photoRef: null,
        storage: const ProductStorage(
            preferred: StorageLocationType.kast, closed: {}),
      );
      expect(await catalog.nameFor('p1'), 'Kipfilet',
          reason: 'naam-cache van het gewijzigde product is ververst');
      expect(gw.calls('productById'), 2);
    });

    test('recepten: cache + invalidatie na eigen wijziging', () async {
      final first = await recipes.listHousehold();
      expect(first, isNotEmpty);
      await recipes.listHousehold();
      expect(gw.calls('recipeList'), 1);

      await recipes.update(
        'r1',
        name: 'Recept r1 (aangepast)',
        description: '',
        ingredients: const [],
        steps: const [],
        portions: 2,
        prepMinutes: 0,
        cookMinutes: 0,
      );
      final second = await recipes.listHousehold();
      expect(second, isNotEmpty);
      expect(gw.calls('recipeList'), 2,
          reason: 'na een eigen wijziging moet "mijn recepten" live');
    });

    test('TTL = 0 (instelling "uit") → altijd live', () async {
      await CacheConfig.setTtl(Duration.zero);
      await recipes.catalog();
      await recipes.catalog();
      expect(gw.calls('recipeList'), 2,
          reason: 'cache uit → beide calls gaan naar de gateway');
    });

    test('huishoudenswissel leegt de caches (SessionState.apply)', () async {
      final session = SessionState();
      session.apply(_session('hhA')); // nog lege caches — mag

      expect(await catalog.nameFor('p1'), 'Kip');
      expect(gw.calls('productById'), 1);

      session.apply(_session('hhB')); // huishouden gewisseld
      expect(await catalog.nameFor('p1'), 'Kip');
      expect(gw.calls('productById'), 2,
          reason: 'data van huishouden A mag niet in B overleven');
    });

    test('sessie-eind leegt de caches (SessionState.clear)', () async {
      final session = SessionState();
      session.apply(_session('hhA'));

      expect(await catalog.nameFor('p1'), 'Kip');
      expect(gw.calls('productById'), 1);

      session.clear(); // logout / account-verwijderd / sessie verloren
      expect(await catalog.nameFor('p1'), 'Kip');
      expect(gw.calls('productById'), 2);
    });

    test('setTtl valideert de grenzen', () async {
      expect(await CacheConfig.setTtl(Duration(minutes: 11)), isNotNull);
      expect(await CacheConfig.setTtl(const Duration(seconds: -1)), isNotNull);
      expect(await CacheConfig.setTtl(const Duration(minutes: 10)), isNull);
    });

    test('TTL wordt lokaal bewaard en weer geladen', () async {
      expect(await CacheConfig.setTtl(const Duration(minutes: 5)), isNull);
      final prefs = SharedPreferencesAsync();
      expect(await prefs.getInt('data_cache_ttl_seconds'), 300);

      CacheConfig.resetForTests();
      expect(CacheConfig.ttl, CacheConfig.defaultTtl);

      await CacheConfig.load();
      expect(CacheConfig.ttl, const Duration(minutes: 5));
    });
  });

  group('naam-lookup (UUID → naam): tijdelijke fout en cache-uit', () {
    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      CacheConfig.resetForTests();
    });

    tearDown(() {
      SharedPreferencesAsyncPlatform.instance = null;
      CacheConfig.resetForTests();
    });

    test('eenmalige 429 (rate-limiet) → géén sessie-lange UUID-labels',
        () async {
      var p1Calls = 0;
      final client = MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'GET' && path == '/recipes/products') {
          // Brede ophaling lukt, maar bevat p1 niet → per-id fallback.
          return _json(200, _productPage([_productJson('p9', 'Anders')]));
        }
        if (request.method == 'GET' && path == '/recipes/products/p1') {
          p1Calls++;
          if (p1Calls == 1) {
            return _json(429, {
              'code': 'RATE_LIMITED',
              'message': 'Te veel verzoeken.',
            });
          }
          return _json(200, _productJson('p1', 'Kip'));
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      });
      final catalog = ProductCatalogService(_api(client));

      final first = await catalog.namesFor(['p1']);
      expect(first, isEmpty,
          reason: 'mislukte ophaling → id blijft onopgelost (best-effort)');
      expect(p1Calls, 1);

      // Testomstandigheid: leeg herpogingsvenster (standaard 60 s).
      // Na dit venster MOET de volgende ophaling herproberen — de oude
      // implementatie onthield de mislukking permanent (de klacht:
      // "UUID's in plaats van namen").
      ProductCatalogService.failedRetryAfter = Duration.zero;
      addTearDown(() => ProductCatalogService.failedRetryAfter =
          const Duration(seconds: 60));

      final second = await catalog.namesFor(['p1']);
      expect(second, {'p1': 'Kip'},
          reason: 'geen permanente UUID-labels na een eenmalige 429');
      expect(p1Calls, 2, reason: 'herpoging na het venster');
    });

    test('cache uit (TTL = 0) → naam- en allergen-lookup werken nog',
        () async {
      await CacheConfig.setTtl(Duration.zero);
      final gw = _gateway();
      final catalog = ProductCatalogService(_api(gw.client));

      // Brede ophaling: beide namen rechtstreeks uit de pagina
      // (vóór de fix: leeg map, want "de cache bewaart niets").
      final names = await catalog.namesFor(['p1', 'p2']);
      expect(names, {'p1': 'Kip', 'p2': 'Rijst'});

      // Per-id lookup: géén cache nodig.
      expect(await catalog.nameFor('p1'), 'Kip');

      // Allergen-lookup: een lege lijst is óók een geldige oplossing
      // (het product heeft gewoon géén allergenen).
      final allergens = await catalog.allergensFor(['p1']);
      expect(allergens, {'p1': const <String>[]});
    });

    test('concurrente naam- + allergen-lookup delen één per-id request',
        () async {
      var p1Calls = 0;
      final client = MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'GET' && path == '/recipes/products') {
          return _json(200, _productPage(const []));
        }
        if (request.method == 'GET' && path == '/recipes/products/p1') {
          p1Calls++;
          return _json(200, {
            'id': 'p1',
            'global': true,
            'name': 'Kip',
            'category': 'vlees',
            'unit': 'gram',
            'allergens': ['melk'],
          });
        }
        return _json(404, {'code': 'NOT_FOUND', 'message': 'Onbekend.'});
      });
      final catalog = ProductCatalogService(_api(client));

      final results = await Future.wait([
        catalog.nameFor('p1'),
        catalog.allergensFor(['p1']),
      ]);
      expect(results[0], 'Kip');
      expect(results[1], {'p1': ['melk']});
      expect(p1Calls, 1, reason: 'deduplicatie: één gedeelde ophaling');
    });
  });

  group('instellingen-UI (Algemeen → Gegevens-cache)', () {
    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      CacheConfig.resetForTests();
    });

    tearDown(() {
      SharedPreferencesAsyncPlatform.instance = null;
      CacheConfig.resetForTests();
    });

    testWidgets(
        'tile toont de standaard-TTL; keuze bewaren werkt en slaat op',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: GeneralSection())),
      );
      addTearDown(CacheConfig.resetForTests);

      // Standaard: 3 minuten.
      expect(find.text('Gegevens-cache (TTL)'), findsOneWidget);
      expect(find.text('3 min'), findsOneWidget);

      // Dialoog openen en een andere waarde kiezen.
      await tester.tap(find.text('Gegevens-cache (TTL)'));
      await tester.pumpAndSettle();
      expect(find.text('Uit — haal alles altijd live op'), findsOneWidget);
      expect(find.text('3 minuten (standaard)'), findsOneWidget);
      expect(find.text('10 minuten'), findsOneWidget);

      await tester.tap(find.text('1 minuut'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bewaren'));
      await tester.pumpAndSettle();

      // Dialoog gesloten, de nieuwe waarde is zichtbaar én lokaal bewaard.
      expect(find.text('Bewaren'), findsNothing);
      expect(find.text('1 min'), findsOneWidget);
      final prefs = SharedPreferencesAsync();
      expect(await prefs.getInt('data_cache_ttl_seconds'), 60);
    });
  });
}
