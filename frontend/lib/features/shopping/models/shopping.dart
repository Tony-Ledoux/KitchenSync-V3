// Boodschappenlijst-modellen (API.md §5, v0.1.34) — 1-op-1 met de
// planning-service DTO's, zodat API-responses direct geparst kunnen worden.

/// Eén boodschappenlijst-item (API.md §5 `ShoppingListItem`, v0.1.34).
///
/// [quantity]/[unit] zijn optioneel en gaan **samen**: een aantal zonder
/// eenheid is server-side `400 VALIDATION_ERROR`. [checkedBy] = het
/// profiel (lid óf kind) dat het laatst afvinkte; `null` = nog niet
/// (opnieuw) afgevinkt. [addedBy] = het profiel dat het (her)toevoegde.
///
/// De server deelt géén dubbele rijen (dat mag — echt boodschappenlijstje);
/// de volgorde in de lijst = `createdAt` (oudste eerst), daarna id.
class ShoppingItem {
  const ShoppingItem({
    required this.id,
    required this.name,
    this.quantity,
    this.unit,
    this.checked = false,
    this.checkedBy,
    this.addedBy,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;

  /// Optioneel aantal (met eenheid) — `null` = simpel "1 stuks".
  final num? quantity;

  /// Eenheid bij [quantity] (bv. `gram`, `stuks`) — alleen zinnig met [quantity].
  final String? unit;

  final bool checked;
  final String? checkedBy;
  final String? addedBy;

  /// ISO-8601 `Instant`-strings (API.md §1.1: tijdstippen als ISO-strings).
  final String? createdAt;
  final String? updatedAt;

  /// Aantal + eenheid in één toonbaar label: `1,5 kg`, `2 stuks`;
  /// `''` als er géén aantal staat.
  String get quantityLabel {
    if (quantity == null || unit == null || unit!.isEmpty) return '';
    return '${formatQuantity(quantity!.toDouble())} $unit';
  }

  factory ShoppingItem.fromJson(Map<String, dynamic> json) => ShoppingItem(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        quantity: json['quantity'] is num ? (json['quantity'] as num) : null,
        unit: json['unit'] is String ? json['unit'] as String : null,
        checked: json['checked'] is bool ? (json['checked'] as bool) : false,
        checkedBy: json['checkedBy'] is String ? json['checkedBy'] as String : null,
        addedBy: json['addedBy'] is String ? json['addedBy'] as String : null,
        createdAt: json['createdAt'] is String ? json['createdAt'] as String : null,
        updatedAt: json['updatedAt'] is String ? json['updatedAt'] as String : null,
      );
}

/// Eén ontbrekend ingrediënt (API.md §5 missing-items, v0.1.34):
/// het tekort (recept-hoeveelheid − voorraad) als boodschappenitem.
///
/// [avoidedBy] = de profiel-ids (leden én kinderen) die dit product
/// vermijden (`avoidProducts`); leeg = niemand vermijdt het. De UI toont
/// dat als waarschuwing ("vermijdt door N profiel"), niet als blokker.
class MissingItemEntry {
  const MissingItemEntry({
    required this.name,
    required this.quantity,
    this.unit,
    this.avoidedBy = const [],
  });

  final String name;
  final num quantity;
  final String? unit;
  final List<String> avoidedBy;

  String get quantityLabel {
    if (unit == null || unit!.isEmpty) return formatQuantity(quantity.toDouble());
    return '${formatQuantity(quantity.toDouble())} $unit';
  }

  factory MissingItemEntry.fromJson(Map<String, dynamic> json) => MissingItemEntry(
        name: json['name'] as String? ?? '',
        quantity: json['quantity'] is num ? (json['quantity'] as num) : 0,
        unit: json['unit'] is String ? json['unit'] as String : null,
        avoidedBy: (json['avoidedBy'] is List<dynamic>
            ? (json['avoidedBy'] as List<dynamic>)
            : const <dynamic>[])
            .whereType<String>()
            .toList(),
      );
}

/// `GET /planning/missing-items?from=` (v0.1.34): de tekorten over het
/// 7-daags venster `[from … from+6]`.
///
/// [mealsCount] = het aantal geplande maaltijden in het venster (context
/// voor de UI — 0 = er ontbreekt niets omdat er niets gepland is).
/// [unavailable] = de voorraad óf recepten waren niet te raadplegen —
/// de UI toont dan een hint, **niet** "niets ontbreekt" (geen items).
class MissingItems {
  const MissingItems({
    required this.from,
    required this.mealsCount,
    required this.items,
    required this.unavailable,
  });

  final String from;
  final int mealsCount;
  final List<MissingItemEntry> items;
  final bool unavailable;

  factory MissingItems.fromJson(Map<String, dynamic> json) => MissingItems(
        from: json['from'] as String? ?? '',
        mealsCount: json['mealsCount'] is num ? (json['mealsCount'] as num).toInt() : 0,
        items: (json['items'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map(MissingItemEntry.fromJson)
            .toList(),
        unavailable: json['unavailable'] as bool? ?? false,
      );
}

/// `POST /planning/shoppinglist/from-missing` (v0.1.34): de berekende
/// tekorten toegevoegd aan de lijst.
///
/// [skipped] = het aantal items dat al **(ongevinkt)** op de lijst stond
/// en daarom niet opnieuw werd toegevoegd (zelfde naam, case-insensitief).
class FromMissingResult {
  const FromMissingResult({required this.added, required this.skipped});

  final List<ShoppingItem> added;
  final int skipped;

  factory FromMissingResult.fromJson(Map<String, dynamic> json) => FromMissingResult(
        added: (json['added'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map(ShoppingItem.fromJson)
            .toList(),
        skipped: json['skipped'] is num ? (json['skipped'] as num).toInt() : 0,
      );
}

/// Getal → toonbaar (Nederlandse decimaal-komma): `1.0` → `1`, `0.75` →
/// `0,75` — zelfde conventie als de voorraad (v0.1.32) en overal in de app.
String formatQuantity(num value) {
  final s = value.toDouble().toStringAsFixed(4).replaceAll(RegExp(r'0+$'), '');
  final trimmed = s.endsWith('.') ? s.substring(0, s.length - 1) : s;
  return trimmed.replaceAll('.', ',');
}
