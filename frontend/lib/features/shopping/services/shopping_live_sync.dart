import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:frontend/core/data/sse_stream.dart';

import '../models/shopping.dart';
import 'shopping_service.dart';

/// Live-sync van de boodschappenlijst (API.md §11, v0.1.34): de volledige
/// staat via `GET /planning/shoppinglist` + daarop de SSE-events, met bij
/// stream-herstel een volledige re-sync (dat is het herstelpad uit §11).
///
/// Reconnect (met backoff) alleen **nadat** de stream minstens één keer
/// daadwerkelijk geopend was (het client-signaal `connected`, zie
/// [SseClient]). Kan de stream nooit open (404 = geen lid, gateway down)
/// dan niet in een lus herhalen — de lijst zelf blijft volledig bruikbaar,
/// alleen de live-sync ontbreekt.
///
/// [items] = de gezamenlijke lijst van het actieve huishouden; ongecheckte
/// items eerst, daarna `createdAt` (oudste eerst).
class ShoppingLiveSync extends ChangeNotifier {
  ShoppingLiveSync(
    this._service, {
    Stream<SseEvent> Function()? eventsSource,
  }) : _eventsSource = eventsSource ?? _service.events;

  final ShoppingService _service;

  /// Bron van de SSE-events. Standaard [ShoppingService.events]; in tests
  /// injecteerbaar met een controleerbare stream (zodat de reconnect-cyclus
  /// niet door een direct-voltokende [MockClient]-body wordt getriggerd).
  final Stream<SseEvent> Function() _eventsSource;

  /// Reconnect-kas: eerste wachttijd en plafond (exponentieel oplopend,
  /// gereset naar [initial] zodra de stream weer een `connected` gaf).
  static const Duration _initialBackoff = Duration(seconds: 1);
  static const Duration _maxBackoff = Duration(seconds: 15);

  StreamSubscription<SseEvent>? _events;
  Timer? _reconnectTimer;
  Duration _backoff = _initialBackoff;
  bool _disposed = false;
  bool _everConnected = false;
  bool _connecting = false;

  List<ShoppingItem> _items = const [];

  /// De gezamenlijke lijst (ongevinkt eerst, daarna `createdAt`-volgorde).
  List<ShoppingItem> get items => List.unmodifiable(_items);

  /// Initiele laden (de re-sync, §11) + events erop aansluiten.
  ///
  /// Geeft door als de eerste `GET` mislukt (de pagina toont dan zijn
  /// fout-état met retry); latere storingen worden afgehandeld volgens
  /// het klas-document (backoff-reconnect, alleen als ooit verbonden).
  Future<void> start() async {
    _items = await _service.list();
    _resort();
    notifyListeners();
    _attach();
  }

  /// Volledige re-sync op verzoek (bv. na een lokaal uitgevoerde mutatie
  /// die zelf niet via een SSE-event zichtbaar is in deze session).
  Future<void> refresh() async {
    _items = await _service.list();
    _resort();
    if (!_disposed) notifyListeners();
  }

  /// Events erop aansluiten (één actieve stream tegelijk).
  void _attach() {
    if (_disposed || _events != null) return;
    _events = _eventsSource().listen(
      _apply,
      onDone: _handleDisconnect,
      onError: (Object _) => _handleDisconnect(),
    );
  }

  /// Na een drop: eerst de volledige staat, daarna weer events (§11).
  ///
  /// [_connecting] voorkomt dat er twee parallelle reconnects lopen (bv. een
  /// timer die net afloopt terwijl een eerdere re-sync nog duurt); het
  /// wordt in `finally` gereset zodat de <b>volgende</b> drop wél opnieuw
  /// mag verbinden.
  Future<void> _connect() async {
    if (_disposed || _connecting) return;
    _connecting = true;
    try {
      try {
        _items = await _service.list();
      } catch (_) {
        // Re-sync mislukt (netwerk): oude staat blijft staan, opnieuw
        // proberen met de backoff.
        if (!_disposed) _scheduleReconnect();
        return;
      }
      if (_disposed) return;
      _resort();
      notifyListeners();
      _attach();
    } finally {
      _connecting = false;
    }
  }

  void _handleDisconnect() {
    if (_events == null) return;
    _events = null;
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_disposed || !_everConnected) return;
    final delay = _backoff;
    _backoff = _backoff < _maxBackoff ? _backoff * 2 : _maxBackoff;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, _connect);
  }

  // ── Event-handling ────────────────────────────────────────────────────

  void _apply(SseEvent event) {
    if (_disposed) return;
    switch (event.event) {
      case 'connected':
        // Client-signaal uit [SseClient]: de stream staat (200) — vanaf
        // hier mag bij een drop gered-connect worden.
        _everConnected = true;
        _backoff = _initialBackoff;
        return;
      case 'item-added':
      case 'item-changed':
        final item = _itemOf(event);
        if (item == null) return;
        // Upsert op id: vervangen óf toevoegen (nieuwe items hebben de
        // jongste `createdAt`, dus ze komen na _resort() automatisch
        // aan het eind van de ongecheckte sectie).
        _items = [
          for (final existing in _items)
            if (existing.id != item.id) existing,
          item,
        ];
        _resort();
        break;
      case 'item-removed':
        final id = event.dataJson?['id'];
        if (id is! String) return;
        _items = [for (final existing in _items) if (existing.id != id) existing];
        break;
      case 'list-cleared':
        _items = const [];
        break;
      default:
        return; // `pong` (keep-alive) + onbekende events: géén state-wijziging.
    }
    notifyListeners();
  }

  static ShoppingItem? _itemOf(SseEvent event) {
    final json = event.dataJson;
    if (json == null) return null;
    final item = json['item'];
    return item is Map<String, dynamic> ? ShoppingItem.fromJson(item) : null;
  }

  /// App-conventie: ongecheckte items eerst, daarin `createdAt` (oudste
  /// eerst), id als tie-breaker.
  void _resort() {
    _items = [..._items]..sort((a, b) {
      if (a.checked != b.checked) return a.checked ? 1 : -1;
      final byDate = (a.createdAt ?? '').compareTo(b.createdAt ?? '');
      if (byDate != 0) return byDate;
      return a.id.compareTo(b.id);
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _events?.cancel();
    _reconnectTimer?.cancel();
    super.dispose();
  }
}
