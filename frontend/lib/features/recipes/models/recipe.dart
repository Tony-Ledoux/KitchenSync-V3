/// Recept uit API.md §4 — huishoud-eigen recept of globaal
/// catalogus-recept (`householdId == null`, `global == true`).
///
/// Foto's zijn uitsluitend `files/…`-refs (API.md §7, scope `recipes`):
/// [photoRefs] is de galerij (volgorde = opslaggvolgorde), [mainPhotoRef]
/// de hoofd-foto (moet één van [photoRefs] zijn). Ingrediënten refereren
/// een catalogus-product ([RecipeIngredient.productId]) of een vrije naam
/// ([RecipeIngredient.customName]); de app gebruikt alleen catalogus-
/// producten.
class Recipe {
  const Recipe({
    required this.id,
    required this.global,
    this.householdId,
    required this.name,
    this.description,
    this.category,
    this.photoRefs = const [],
    this.mainPhotoRef,
    this.ingredients = const [],
    this.steps = const [],
    this.portions,
    this.prepMinutes,
    this.cookMinutes,
    this.originRecipeId,
    this.createdAt,
    this.updatedAt,
  });

  final String id;

  /// `true` = globaal (alleen-lezen, te forken); `false` = huishoud-eigen.
  final bool global;

  /// Huishouden-eigenaar; `null` = globaal.
  final String? householdId;

  final String name;
  final String? description;

  /// Recept-categorie-slug (API.md §4, v0.1.26): hoofdmaaltijd | snack |
  /// dessert | drank | andere; `null` = niet gecategoriseerd.
  final String? category;

  /// Foto-galerij (refs + opeindigingsmoment per foto).
  final List<RecipePhoto> photoRefs;

  /// Hoofd-foto; `null` = geen expliciete keuze. Moet in [photoRefs] staan.
  final String? mainPhotoRef;

  final List<RecipeIngredient> ingredients;

  /// Stap-voor-stap (plain strings, API.md §4).
  final List<String> steps;

  final int? portions;
  final int? prepMinutes;
  final int? cookMinutes;

  /// `null` = niet geforkt; anders het id van het (globale) bronnecept
  /// dat de `POST /recipes/{id}/fork`-call heeft gekopieerd.
  final String? originRecipeId;

  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory Recipe.fromJson(Map<String, dynamic> json) => Recipe(
        id: json['id'] as String? ?? '',
        global: json['global'] as bool? ?? false,
        householdId: json['householdId'] as String?,
        name: json['name'] as String? ?? '',
        description: json['description'] as String?,
        category: json['category'] as String?,
        photoRefs: (json['photoRefs'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map(RecipePhoto.fromJson)
            .toList(),
        mainPhotoRef: json['mainPhotoRef'] as String?,
        ingredients:
            (json['ingredients'] as List<dynamic>? ?? const <dynamic>[])
                .whereType<Map<String, dynamic>>()
                .map(RecipeIngredient.fromJson)
                .toList(),
        steps: (json['steps'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<String>()
            .toList(),
        portions: (json['portions'] as num?)?.toInt(),
        prepMinutes: (json['prepMinutes'] as num?)?.toInt(),
        cookMinutes: (json['cookMinutes'] as num?)?.toInt(),
        originRecipeId: json['originRecipeId'] as String?,
        createdAt: _parse(json['createdAt']),
        updatedAt: _parse(json['updatedAt']),
      );

  static DateTime? _parse(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;
}

/// Recept-categorie-slags met de Nederlandse weergavenaam (API.md §4,
/// v0.1.26) — de weergavevolgorde in keuzelijsten en op kaarten.
const Map<String, String> recipeCategoryLabels = {
  'hoofdmaaltijd': 'Hoofdmaaltijd',
  'snack': 'Snack',
  'dessert': 'Dessert',
  'drank': 'Drank',
  'andere': 'Andere',
};

/// Eén foto in de recept-galerij (API.md §4 `photoRefs[]`).
class RecipePhoto {
  const RecipePhoto({required this.ref, this.createdAt});

  /// `files/…`-ref (API.md §7, scope `recipes`).
  final String ref;

  /// Wanneer de ref aan de recept is toegevoegd.
  final DateTime? createdAt;

  factory RecipePhoto.fromJson(Map<String, dynamic> json) => RecipePhoto(
        ref: json['ref'] as String? ?? '',
        createdAt:
            json['createdAt'] is String ? DateTime.tryParse(json['createdAt'] as String) : null,
      );
}

/// Ingrediënt (API.md §4): `productId` (catalogus) óf `customName`
/// (vrije tekst) — één van de twee is verplicht. De app slaat alleen
/// catalogus-producten op.
class RecipeIngredient {
  const RecipeIngredient({
    this.productId,
    this.customName,
    required this.quantity,
    required this.unit,
  });

  final String? productId;
  final String? customName;
  final double quantity;
  final String unit;

  /// Toonbare naam: de productnaam bij een catalogus-product, anders de
  /// vrije naam, anders de ruwe product-id (server-data die de app niet
  /// kan oplossen).
  String displayLabel(String? productName) {
    if (customName != null && customName!.isNotEmpty) return customName!;
    if (productName != null && productName.isNotEmpty) return productName;
    return productId ?? 'Onbekend product';
  }

  factory RecipeIngredient.fromJson(Map<String, dynamic> json) =>
      RecipeIngredient(
        productId: json['productId'] as String?,
        customName: json['customName'] as String?,
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
        unit: json['unit'] as String? ?? '',
      );
}
