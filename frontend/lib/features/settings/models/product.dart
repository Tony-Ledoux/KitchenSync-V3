/// Product uit de productcatalogus (API.md §4 `GET /recipes/products`) —
/// de velden die de profiel-picker en de chip-weergave nodig hebben.
/// `units`/`storage`/`allergens` zitten in de response maar worden hier
/// niet gebruikt (die horen bij voorraad/recepten).
class Product {
  const Product({
    required this.id,
    required this.global,
    required this.name,
    required this.category,
    this.photoRef,
  });

  final String id;
  final bool global;
  final String name;
  final String category;

  /// `files/…`-ref (API.md §7) voor het productfoto-tile; `null` = geen foto.
  final String? photoRef;

  factory Product.fromJson(Map<String, dynamic> json) => Product(
        id: json['id'] as String,
        global: json['global'] as bool? ?? false,
        name: json['name'] as String? ?? '',
        category: json['category'] as String? ?? '',
        photoRef: json['photoRef'] as String?,
      );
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
