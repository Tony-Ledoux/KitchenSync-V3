// Voorraaditem — 1-op-1 met `docs/API.md` §6 (stock-service):
// `InventoryItem`. De voedselveiligheid-velden (`thawed`, `openedAt`,
// `placedAt`) zijn toegevoegd in v0.1.29. Structuurde hoeveelheid
// (`quantity` getal + statische `unit`) sinds v0.1.32 — vóór: vrije
// tekst `quantityText` + optionele `customUnit`.
library;

/// Herkomst van een voorraaditem (API.md §6: `InventoryItem.source`):
/// `null` of `{type: PREPARED_MEAL, mealId?, recipeId?}` — `mealId`/
/// `recipeId` zijn optioneel (een restje zonder gekoppelde maaltijd).
class InventoryItemSource {
  const InventoryItemSource({required this.type, this.mealId, this.recipeId});

  final String type;
  final String? mealId;
  final String? recipeId;

  bool get isPreparedMeal => type == 'PREPARED_MEAL';

  factory InventoryItemSource.fromJson(Map<String, dynamic> json) =>
      InventoryItemSource(
        type: json['type'] as String? ?? '',
        mealId: json['mealId'] as String?,
        recipeId: json['recipeId'] as String?,
      );
}

/// Eén voorraaditem van het **actieve huishouden** (API.md §6).
///
/// `locationId == null` betekent: het item ligt in de **Inname** (staging) —
/// nog geen opslaglocatie toegewezen (v0.1.18).
class InventoryItem {
  const InventoryItem({
    required this.id,
    this.locationId,
    this.productId,
    this.customName,
    this.unit,
    required this.quantity,
    this.expiresAt,
    this.source,
    required this.createdAt,
    this.thawed = false,
    this.openedAt,
    required this.placedAt,
  });

  final String id;

  /// `null` = Inname (staging).
  final String? locationId;

  /// Product uit de catalogus; `null` bij een eigen (huishoud-)item.
  final String? productId;

  /// Naam van een eigen item; `null` bij een catalogus-product.
  final String? customName;

  /// Statische eenheid van het item (v0.1.32: "stuks", "fles", "g", …).
  /// Vóór v0.1.32: `customUnit` (alleen bij eigen items).
  final String? unit;

  /// Hoeveelheid (getal) in [unit] (v0.1.32; de server rekent mee —
  /// consume/split trekken af). Vóór v0.1.32: vrije tekst `quantityText`.
  final double quantity;

  /// Toonbare hoeveelheid: `1 fles`, `750 g` (getal + statische eenheid).
  String get quantityLabel => unit == null || unit!.isEmpty
      ? formatQuantity(quantity)
      : '${formatQuantity(quantity)} $unit';

  /// Vervaldatum (LocalDate — geen tijdsdeel).
  final DateTime? expiresAt;

  /// Restjes-herkomst (API: `source`); `null` = gewone voorraad.
  final InventoryItemSource? source;

  /// Aangemaakt (Instant).
  final DateTime createdAt;

  /// **Ontdooide** (v0.1.29): `true` zodra het item uit een DIEPVRIEZER-
  /// locatie verplaatst is (automatisch door de server); de user kan het
  /// via `PATCH thawed` weer op `false` forceren (override).
  final bool thawed;

  /// Datum waarop het product geopend is (LocalDate); `null` = nog niet
  /// als geopend gemarkeerd.
  final DateTime? openedAt;

  /// Sinds wanneer het item in zijn huidige locatie/Inname ligt (Instant;
  /// automatisch bijgewerkt door de server bij elke locatie-wissel).
  final DateTime placedAt;

  /// `true` als het item nog in de Inname ligt (nog niet weggelaten).
  bool get isStaged => locationId == null;

  /// Toonbare naam: de eigen naam, anders een fallback (de pagina vult de
  /// productnaam uit de catalogus in — best-effort).
  String get displayName => customName ?? 'Product';

  /// JSON-decodering (API.md §6 `ItemDto`): `LocalDate`-velden komen als
  /// `yyyy-MM-dd`, `Instant`-velden als ISO-8601.
  factory InventoryItem.fromJson(Map<String, dynamic> json) => InventoryItem(
        id: json['id'] as String,
        locationId: json['locationId'] as String?,
        productId: json['productId'] as String?,
        customName: json['customName'] as String?,
        unit: json['unit'] as String?,
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
        expiresAt: _parseLocalDate(json['expiresAt'] as String?),
        source: json['source'] is Map<String, dynamic>
            ? InventoryItemSource.fromJson(json['source'] as Map<String, dynamic>)
            : null,
        createdAt: _parseInstant(json['createdAt'] as String?),
        thawed: json['thawed'] as bool? ?? false,
        openedAt: _parseLocalDate(json['openedAt'] as String?),
        placedAt: _parseInstant(json['placedAt'] as String?),
      );

  /// `yyyy-MM-dd` → date-only [DateTime]; onherkenbaar/afwezig → `null`.
  static DateTime? _parseLocalDate(String? value) {
    if (value == null) return null;
    final parts = value.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime(y, m, d);
  }

  /// ISO-8601 (Instant) → [DateTime]; afwezig → nu (defensive: de server
  /// stuurt het veld altijd mee).
  static DateTime _parseInstant(String? value) =>
      DateTime.tryParse(value ?? '') ?? DateTime.now();

  /// `yyyy-MM-dd` (LocalDate-body) uit een date-only [DateTime];
  /// `null` → `null` (null-aware map-element: het veld wordt dan weggelaat).
  static String? localDate(DateTime? date) =>
      date == null
          ? null
          : '${date.year.toString().padLeft(4, '0')}-'
              '${date.month.toString().padLeft(2, '0')}-'
              '${date.day.toString().padLeft(2, '0')}';

  /// `dd/mm/jjjj` — de toonvorm die overal in de app geldt.
  static String formatDisplay(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  /// Getal → toonbaar: `1.0` → `1`, `0.75` → `0,75` (Nederlandse
  /// decimaal-komma), `750.0` → `750`.
  static String formatQuantity(double value) {
    final s = value.toStringAsFixed(4).replaceAll(RegExp(r'0+$'), '');
    final trimmed = s.endsWith('.') ? s.substring(0, s.length - 1) : s;
    return trimmed.replaceAll('.', ',');
  }
}

/// Getal → toonbaar (Nederlandse decimaal-komma): `1.0` → `1`,
/// `0.75` → `0,75` — voor invoer-/toon-velden met hoeveelheden (v0.1.32).
String formatQuantity(double value) => InventoryItem.formatQuantity(value);

/// Toonbaar → getal: accepteert komma of punt als decimaalteken;
/// leeg/onherkenbaar → `null`.
double? parseQuantity(String text) {
  final t = text.trim().replaceAll(',', '.');
  if (t.isEmpty) return null;
  return double.tryParse(t);
}

/// Dagen-tekst voor "geopend sinds X" (client-side weergave, v0.1.29):
/// 0 = vandaag, 1 = gisteren, ≥2 = "X dagen".
String formatOpenedAgo(DateTime openedAt, DateTime now) {
  final days = DateTime(now.year, now.month, now.day)
      .difference(DateTime(openedAt.year, openedAt.month, openedAt.day))
      .inDays;
  if (days <= 0) return 'vandaag';
  if (days == 1) return 'gisteren';
  return '$days dagen';
}

/// Verval-relatie voor de badges/labels (client-side, v0.1.29):
/// `null` = géén verval; daarna negatief (verlopen), 0 (vandaag), 1 (morgen),
/// en positief = over X dagen.
int? daysUntilExpiry(InventoryItem item, DateTime now) {
  final e = item.expiresAt;
  if (e == null) return null;
  return DateTime(e.year, e.month, e.day)
      .difference(DateTime(now.year, now.month, now.day))
      .inDays;
}

/// Toontekst voor het verval: "verlopen op 12/12", "vervalt vandaag",
/// "vervalt morgen", "vervalt over X d", "tot X".
String expiryLabel(InventoryItem item, DateTime now) {
  final days = daysUntilExpiry(item, now);
  final date = item.expiresAt;
  if (days == null || date == null) return 'geen verval';
  final s = InventoryItem.formatDisplay(date);
  if (days < 0) return 'verlopen op $s';
  if (days == 0) return 'vervalt vandaag';
  if (days == 1) return 'vervalt morgen';
  if (days <= 7) return 'vervalt over $days d';
  return 'tot $s';
}

/// "Hoe lang in de Inname" — uren (client-side, v0.1.29); basis voor de
/// 2-uur-hint bij bederfelijke items.
int hoursInStaging(InventoryItem item, DateTime now) =>
    now.difference(item.placedAt).inHours;

/// Eén venster van de discard-stats (API.md §6, v0.1.35:
/// `DiscardStats.Period`): [expired] = items die al verlopen waren op het
/// moment van verwijderen, [discarded] = items die (nog) niet verlopen
/// waren (weggegooid). "Gebruikt tijdens het koken" (consume) telt níét
/// mee — de server logt dat niet als afval.
class DiscardStatsPeriod {
  const DiscardStatsPeriod({required this.expired, required this.discarded});

  final int expired;
  final int discarded;

  int get total => expired + discarded;

  factory DiscardStatsPeriod.fromJson(Map<String, dynamic> json) =>
      DiscardStatsPeriod(
        expired: (json['expired'] as num?)?.toInt() ?? 0,
        discarded: (json['discarded'] as num?)?.toInt() ?? 0,
      );
}

/// Cumulatieve tellers weggegooid & verlopen (API.md §6, v0.1.35:
/// `DiscardStats`) — Home-dashboard: de laatste 7 / 30 / 365 dagen.
class DiscardStats {
  const DiscardStats({
    required this.week,
    required this.month,
    required this.year,
  });

  final DiscardStatsPeriod week;
  final DiscardStatsPeriod month;
  final DiscardStatsPeriod year;

  factory DiscardStats.fromJson(Map<String, dynamic> json) => DiscardStats(
        week: _period(json['week']),
        month: _period(json['month']),
        year: _period(json['year']),
      );

  static DiscardStatsPeriod _period(dynamic raw) =>
      raw is Map<String, dynamic>
          ? DiscardStatsPeriod.fromJson(raw)
          : const DiscardStatsPeriod(expired: 0, discarded: 0);
}
