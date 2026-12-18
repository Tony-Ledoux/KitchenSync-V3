import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/sse_stream.dart';

import '../models/shopping.dart';

/// Boodschappenlijst (API.md §5, v0.1.34): CRUD, de missing-items-flow
/// (`GET /planning/missing-items` + `POST /planning/shoppinglist/from-
/// missing`) en de SSE-live-sync (`GET /planning/shoppinglist/events`, §11).
///
/// De tenant-context (`householdId`) komt uitsluitend uit de
/// gateway-headers (AGENTS.md) — géén enkele body hieronder bevat die.
class ShoppingService {
  ShoppingService(this._api);

  final ApiClient _api;
  late final SseClient _sse = SseClient(_api);

  // ── Boodschappenlijst (CRUD) ──────────────────────────────────────────

  /// `GET /planning/shoppinglist` — de volledige lijst (in
  /// `createdAt`-volgorde). **Ook de re-sync-bron bij stream-herstel** (§11).
  Future<List<ShoppingItem>> list() async {
    final json = await _api.call('GET', '/planning/shoppinglist');
    final items = _map(json)['items'] as List<dynamic>? ?? const <dynamic>[];
    return items
        .whereType<Map<String, dynamic>>()
        .map(ShoppingItem.fromJson)
        .toList();
  }

  /// `POST /planning/shoppinglist` → `201` + het item.
  ///
  /// [quantity] zonder [unit] → `400 VALIDATION_ERROR` (server-side);
  /// stuur ze daarom samen of laat ze samen leeg. `checked` start op
  /// `false`, `addedBy` = de aanroeper (uit `X-User-Id`).
  Future<ShoppingItem> create(
    String name, {
    num? quantity,
    String? unit,
  }) async {
    final body = <String, dynamic>{'name': name};
    if (quantity != null) body['quantity'] = quantity;
    if (unit != null) body['unit'] = unit;
    final json = await _api.call('POST', '/planning/shoppinglist', body: body);
    return ShoppingItem.fromJson(_map(json));
  }

  /// `PATCH /planning/shoppinglist/{id}` — **alleen meegegeven velden**
  /// (`null` = ongewijzigd). `checked: true` vult `checkedBy` met de
  /// aanroeper; `checked: false` wist `checkedBy` (ontvinken). Retour =
  /// het bijgewerkte item. Item buiten dit huishouden → `404`.
  Future<ShoppingItem> patch(
    String id, {
    String? name,
    num? quantity,
    String? unit,
    bool? checked,
  }) async {
    final body = <String, dynamic>{};
    if (name != null) body['name'] = name;
    if (quantity != null) body['quantity'] = quantity;
    if (unit != null) body['unit'] = unit;
    if (checked != null) body['checked'] = checked;
    final json = await _api
        .call('PATCH', '/planning/shoppinglist/$id', body: body);
    return ShoppingItem.fromJson(_map(json));
  }

  /// `DELETE /planning/shoppinglist/{id}` → `204`.
  Future<void> remove(String id) async {
    await _api.call('DELETE', '/planning/shoppinglist/$id');
  }

  /// `DELETE /planning/shoppinglist` → `204` — **alles** wissen (ook al
  /// afgevatte rijen). Idempotent (0 rijen = no-op).
  Future<void> clearAll() async {
    await _api.call('DELETE', '/planning/shoppinglist');
  }

  // ── Missing-items ─────────────────────────────────────────────────────

  /// `GET /planning/missing-items?from=YYYY-MM-DD` — de berekende tekorten
  /// over het 7-daags venster `[from … from+6]` (default `from` =
  /// eerstvolgende maandag, zelfde server-default als het weekmenu).
  ///
  /// [MissingItems.unavailable] = `true` als de voorraad óf recepten niet
  /// te raadplegen waren: de UI toont dan een hint, géén items.
  Future<MissingItems> missingItems({String? from}) async {
    final path = from != null && from.isNotEmpty
        ? '/planning/missing-items?from=${Uri.encodeQueryComponent(from)}'
        : '/planning/missing-items';
    final json = await _api.call('GET', path);
    return MissingItems.fromJson(_map(json));
  }

  /// `POST /planning/shoppinglist/from-missing` — zelfde berekening, maar
  /// **toevoegt** de items aan de lijst. Items die al **ongevinkt** op de
  /// lijst staan (zelfde naam, case-insensitief) worden overgeslagen.
  /// Retour = [FromMissingResult] (`{added, skipped}`).
  Future<FromMissingResult> fromMissing({String? from}) async {
    final body = <String, dynamic>{};
    if (from != null && from.isNotEmpty) body['from'] = from;
    final json = await _api.call(
        'POST', '/planning/shoppinglist/from-missing', body: body);
    return FromMissingResult.fromJson(_map(json));
  }

  // ── SSE-live-sync (§11) ───────────────────────────────────────────────

  /// `GET /planning/shoppinglist/events` — de SSE-stream met alle
  /// boodschappenmutaties van het huishouden (events: `item-added`,
  /// `item-changed`, `item-removed`, `list-cleared`, `pong` elke 25 s).
  ///
  /// De stream sluit wanneer de verbinding eindigt; resync + reconnect
  /// (eerst de volledige staat via [list]) is aan de consument — zie
  /// `ShoppingLiveSync`.
  Stream<SseEvent> events() => _sse.open('/planning/shoppinglist/events');

  static Map<String, dynamic> _map(Object? json) =>
      json is Map<String, dynamic> ? json : const <String, dynamic>{};
}
