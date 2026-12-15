import 'package:frontend/features/settings/models/product.dart'
    show ProductStorage, ProductUnit;

// Re-export zodat consumers van dit model die twee contracttypes direct
// kunnen gebruiken (API.md §4).
export 'package:frontend/features/settings/models/product.dart'
    show ProductStorage, ProductUnit;

/// Recept-voorstel uit `POST /ai/generate-recipe` (API.md §8, v0.1.26).
///
/// Belangrijk: dit is **alleen een voorstel** — de AI-service bewaart
/// niets. De app toont het voorstel en pas nadat de gebruiker het
/// expliciet goedkeurt wordt het opgeslagen via [RecipeService]
/// (`POST /recipes`) + [HouseholdProductService] (`POST /recipes/products`
/// voor de ontbrekende producten).
///
/// Ingrediënten refereren een catalogus-product via [RecipeIngredient
/// .productId] óf — voor producten die het huishouden nog niet heeft —
/// een naam die exact overeenkomt met een entry in [newProducts].
class RecipeProposal {
  const RecipeProposal({
    required this.name,
    this.description,
    this.category,
    required this.portions,
    required this.prepMinutes,
    required this.cookMinutes,
    this.ingredients = const [],
    this.steps = const [],
    this.newProducts = const [],
  });

  final String name;
  final String? description;

  /// Recept-categorie-slug (API.md §4: hoofdmaaltijd | snack | dessert |
  /// drank | andere); `null` = niet gecategoriseerd.
  final String? category;

  final int portions;
  final int prepMinutes;
  final int cookMinutes;

  final List<ProposalIngredient> ingredients;

  /// Stap-voor-stap (plain strings).
  final List<String> steps;

  /// Producten die het huishouden (nog) niet heeft, met een voorstel voor
  /// opslagregels + categorie + allergenen, zodat ze bij goedkeuring
  /// aangemaakt kunnen worden via `POST /recipes/products`.
  final List<NewProductProposal> newProducts;

  factory RecipeProposal.fromJson(Map<String, dynamic> json) =>
      RecipeProposal(
        name: json['name'] as String? ?? '',
        description: json['description'] as String?,
        category: json['category'] as String?,
        portions: (json['portions'] as num?)?.toInt() ?? 1,
        prepMinutes: (json['prepMinutes'] as num?)?.toInt() ?? 0,
        cookMinutes: (json['cookMinutes'] as num?)?.toInt() ?? 0,
        ingredients: (json['ingredients'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map(ProposalIngredient.fromJson)
            .toList(),
        steps: (json['steps'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<String>()
            .toList(),
        newProducts: (json['newProducts'] as List<dynamic>? ??
                const <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map(NewProductProposal.fromJson)
            .toList(),
      );
}

/// Ingrediënt in het voorstel: een bestaand product ([productId]) óf een
/// nieuw product (naam → [NewProductProposal.name]).
class ProposalIngredient {
  const ProposalIngredient({
    this.productId,
    required this.name,
    required this.quantity,
    required this.unit,
  });

  /// `null` = het product bestaat nog niet; de naam moet dan overeenkomen
  /// met een [NewProductProposal.name].
  final String? productId;

  final String name;

  final double quantity;

  final String unit;

  factory ProposalIngredient.fromJson(Map<String, dynamic> json) =>
      ProposalIngredient(
        productId: json['productId'] as String?,
        name: json['name'] as String? ?? '',
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
        unit: json['unit'] as String? ?? '',
      );
}

/// Productvoorstel voor `POST /recipes/products` (API.md §4): alle
/// verplichte velden ingevuld (naam, categorie-id, eenheid) + het
/// opslagvoorstel ([storage]).
class NewProductProposal {
  const NewProductProposal({
    required this.name,
    required this.unit,
    this.units = const [],
    required this.category,
    this.allergens = const [],
    this.storage,
  });

  final String name;

  /// Basis-eenheid (verplicht per contract).
  final String unit;

  /// Verpakkingsvarianten met conversie naar de basis-eenheid.
  final List<ProductUnit> units;

  /// Productcategorie-id (UUID uit de productcategorie-masterlist).
  final String category;

  /// EU-14-slugs.
  final List<String> allergens;

  /// Opslagvoorstel (locatietype → duur); `null` = géén regels.
  final ProductStorage? storage;

  factory NewProductProposal.fromJson(Map<String, dynamic> json) =>
      NewProductProposal(
        name: json['name'] as String? ?? '',
        unit: json['unit'] as String? ?? '',
        units: (json['units'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<Map<String, dynamic>>()
            .map(ProductUnit.fromJson)
            .toList(),
        category: json['category'] as String? ?? '',
        allergens: (json['allergens'] as List<dynamic>? ?? const <dynamic>[])
            .whereType<String>()
            .toList(),
        storage: json['storage'] is Map<String, dynamic>
            ? ProductStorage.fromJson(json['storage'] as Map<String, dynamic>)
            : null,
      );
}
