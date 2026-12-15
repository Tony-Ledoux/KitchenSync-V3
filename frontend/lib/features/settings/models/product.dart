import 'storage_location.dart';

/// Product uit de productcatalogus (API.md §4 `GET /recipes/products`) —
/// het **volledige** model (v0.1.15/16): basisvelden (profiel-picker,
/// chip-weergave) én de velden van de Producten-tab: `unit`, `units[]`,
/// `allergens[]`, `photoRef`, `storage` (opslagregels).
class Product {
  const Product({
    required this.id,
    required this.global,
    required this.name,
    required this.category,
    this.unit = '',
    this.units = const [],
    this.allergens = const [],
    this.photoRef,
    this.storage,
  });

  final String id;
  final bool global;
  final String name;
  final String category;

  /// Basis-eenheid (API.md §4: "standaard voor recepten/voorraad").
  final String unit;

  /// Verpakkingsvarianten met conversie naar de basis-eenheid
  /// (`[{name, baseAmount, baseUnit}]`); `[]` = géén varianten.
  final List<ProductUnit> units;

  /// EU-14-slugs uit de allergen-masterlist (API.md §4).
  final List<String> allergens;

  /// `files/…`-ref (API.md §7) voor het productfoto-tile; `null` = geen foto.
  final String? photoRef;

  /// Opslagregels (v0.1.15); `null` = niet ingesteld.
  final ProductStorage? storage;

  factory Product.fromJson(Map<String, dynamic> json) => Product(
        id: json['id'] as String,
        global: json['global'] as bool? ?? false,
        name: json['name'] as String? ?? '',
        category: json['category'] as String? ?? '',
        unit: json['unit'] as String? ?? '',
        units: (json['units'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map(ProductUnit.fromJson)
            .toList(),
        allergens: (json['allergens'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<String>()
            .toList(),
        photoRef: json['photoRef'] as String?,
        storage: json['storage'] is Map<String, dynamic>
            ? ProductStorage.fromJson(json['storage'] as Map<String, dynamic>)
            : null,
      );
}

/// Eenheidsoptie met conversie naar de basis-eenheid (API.md §4
/// `Product.units`; bv. kaas: "pakje" = 250 gram = 10 sneetjes).
class ProductUnit {
  const ProductUnit({
    required this.name,
    required this.baseAmount,
    required this.baseUnit,
  });

  final String name;
  final num baseAmount;
  final String baseUnit;

  factory ProductUnit.fromJson(Map<String, dynamic> json) => ProductUnit(
        name: json['name'] as String? ?? '',
        baseAmount: (json['baseAmount'] as num?) ?? 0,
        baseUnit: json['baseUnit'] as String? ?? '',
      );
}

/// Opslagregels van een product (API.md §4, v0.1.15): `preferred` =
/// voorkeurslocatie, `closed` = houdbaarheid van het **gesloten** product
/// per locatietype (`"EXP"` of ISO-8601-duration), `open` = na **openen**
/// (ontbrend = géén open-toestand). Een afwezig locatietype =
/// "mag hier niet".
class ProductStorage {
  const ProductStorage({
    required this.preferred,
    required this.closed,
    this.open,
  });

  /// Voorkeurslocatie (verplicht per contract, API.md §4).
  final StorageLocationType preferred;

  /// Gesloten product: locatietype → `"EXP"` of ISO-8601-duration
  /// (`P7D`, `PT24H`, …). Leeg = géén gesloten-regels.
  final Map<StorageLocationType, String> closed;

  /// Na openen: locatietype → ISO-8601-duration; `null`/leeg = géén
  /// open-toestand.
  final Map<StorageLocationType, String>? open;

  factory ProductStorage.fromJson(Map<String, dynamic> json) {
    Map<StorageLocationType, String> parseMap(Object? value) {
      final map = value is Map<String, dynamic>
          ? value
          : <String, dynamic>{};
      return {
        for (final entry in map.entries)
          StorageLocationType.parse(entry.key): (entry.value as String? ?? ''),
      };
    }

    final openJson = json['open'];
    return ProductStorage(
      preferred: StorageLocationType.parse(json['preferred'] as String?),
      closed: parseMap(json['closed']),
      open: openJson == null ? null : parseMap(openJson),
    );
  }

  /// API-body (API.md §4): locatietypes als **hoofdletter**-keys
  /// (`KAST|IJSKAST|DIEPVRIEZER|ANDER`). Lege `open` wordt nagelaten
  /// (= géén open-toestand, tri-state).
  Map<String, dynamic> toJson() => {
        'preferred': preferred.apiValue,
        'closed': {for (final e in closed.entries) e.key.apiValue: e.value},
        if (open != null && open!.isNotEmpty)
          'open': {for (final e in open!.entries) e.key.apiValue: e.value},
      };

  /// `true` als er minstens één regel (closed of open) is ingesteld.
  bool get hasRules => closed.isNotEmpty || (open?.isNotEmpty ?? false);
}

/// Toonbare (Nederlandse) vorm van een opslagregel-duur (API.md §4):
/// `"EXP"` = tot de fabrieksvervaldatum; ISO-8601-duraties (enkele
/// component, zoals de seed-data en de keuzelijst gebruiken) →
/// "1 week", "24 uur", "3 maanden", …; onherkenbaar → de ruwe waarde.
String formatStorageDuration(String duration) {
  if (duration == 'EXP') return 'tot de vervaldatum';
  final m = RegExp(
          r'^P(?:(\d+)Y)?(?:(\d+)M)?(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?)?$')
      .firstMatch(duration);
  if (m == null) return duration;
  final years = int.tryParse(m.group(1) ?? '');
  if (years != null) return years == 1 ? '1 jaar' : '$years jaar';
  final months = int.tryParse(m.group(2) ?? '');
  if (months != null) return months == 1 ? '1 maand' : '$months maanden';
  final weeks = int.tryParse(m.group(3) ?? '');
  if (weeks != null) return weeks == 1 ? '1 week' : '$weeks weken';
  final days = int.tryParse(m.group(4) ?? '');
  if (days != null) return days == 1 ? '1 dag' : '$days dagen';
  final hours = int.tryParse(m.group(5) ?? '');
  if (hours != null) return '$hours uur';
  return duration;
}

/// Samenvatting van de opslagregels voor de kaart-weergave (NL):
/// "Voorkeur IJskast · Kast: tot de vervaldatum · IJskast na openen: 1 week".
String describeStorage(ProductStorage storage) {
  final parts = <String>['Voorkeur ${storage.preferred.label}'];
  for (final type in StorageLocationType.values) {
    final closed = storage.closed[type];
    if (closed != null) {
      parts.add('${type.label}: ${formatStorageDuration(closed)}');
    }
  }
  for (final type in StorageLocationType.values) {
    final open = storage.open?[type];
    if (open != null) {
      parts.add('${type.label} na openen: ${formatStorageDuration(open)}');
    }
  }
  return parts.join(' · ');
}

/// Eén categorie uit de masterlist (API.md §4 `GET /recipes/product-categories`).
class ProductCategory {
  const ProductCategory({required this.id, required this.name});

  final String id;
  final String name;

  factory ProductCategory.fromJson(Map<String, dynamic> json) => ProductCategory(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
      );
}

/// Gecapitaaliseerde paginatie-retour (API.md §1):
/// `{content, totalElements, totalPages, page, size}`.
class ProductPage {
  const ProductPage({
    required this.content,
    required this.totalElements,
    required this.totalPages,
    required this.page,
    required this.size,
  });

  final List<Product> content;
  final int totalElements;
  final int totalPages;
  final int page;
  final int size;

  bool get hasMore => page + 1 < totalPages;

  factory ProductPage.fromJson(Map<String, dynamic> json) {
    final content = (json['content'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(Product.fromJson)
        .toList();
    return ProductPage(
      content: content,
      totalElements: (json['totalElements'] as num? ?? 0).toInt(),
      totalPages: (json['totalPages'] as num? ?? 0).toInt(),
      page: (json['page'] as num? ?? 0).toInt(),
      size: (json['size'] as num? ?? 0).toInt(),
    );
  }
}
