import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_card.dart';
import 'package:frontend/features/settings/models/product.dart';

/// Productfoto-tile: laadt de bytes via [loader] (`GET /files/{ref}`,
/// tenant-gescopet) en toont een fallback-icoon bij een afwezige foto of
/// een mislukte ophaling.
///
/// Zelfde gedrag als het `_ProductPhoto`-tile in de productpicker, maar
/// hier **deelbaar**: de [ProductCard] én het [ProductFormSheet] tonen
/// met één widget.
class ProductPhotoTile extends StatelessWidget {
  const ProductPhotoTile({
    super.key,
    required this.ref,
    required this.loader,
    this.size = 48,
  });

  /// De `files/…`-ref (API.md §7); `null`/leeg = géén foto.
  final String? ref;

  /// Ladt de bytes van een ref; `null` = géén foto's tonen (tests).
  final Future<Uint8List?> Function(String ref)? loader;

  /// Kantlengte (px) van het vierkant.
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Widget fallback = Icon(
      Icons.image_not_supported_outlined,
      size: size * 0.5,
      color: theme.colorScheme.outline,
    );
    final r = ref;
    final l = loader;
    if (r == null || r.isEmpty || l == null) return fallback;
    return FutureBuilder<Uint8List?>(
      future: l(r),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) return fallback;
        return ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.memory(
            bytes,
            width: size,
            height: size,
            fit: BoxFit.cover,
          ),
        );
      },
    );
  }
}

/// Eén product in de lijst: foto-tile, naam, categorie + eenheid en de
/// opslagregels-samenvatting.
///
/// Tikken = het detail-scherm ([ProductDetailSheet]) — zowel voor
/// **eigen** huishoud-producten als **globale** catalogus-producten
/// (zelfde patroon als [RecipeCard]).
///
/// **Huishoud-product** ([onEdit]/[onDelete] meegegeven): extra
/// "Bewerk"- en "Verwijderen"-knoppen op de kaart; de acties
/// (bewerken/verwijderen, bevestiging, API-calls) blijven op de roepende
/// pagina via de callbacks. [onAddToInventory] staat zowel op eigen
/// als globale producten (beide mogen voorraad-items zijn; de
/// PATCH/DELETE-beperking geldt alleen voor catalogus-producten).
///
/// **Globale catalogus-product** ([onEdit]/[onDelete] `null`):
/// alleen-lezen ten opzichte van de catalogus — géén
/// bewerken/verwijderen-knop (PATCH/DELETE op globale producten →
/// `404`, API.md §4).
class ProductCard extends StatelessWidget {
  const ProductCard({
    super.key,
    required this.product,
    required this.photoLoader,
    required this.categoryName,
    required this.onTap,
    this.onAddToInventory,
    this.onEdit,
    this.onDelete,
  });

  final Product product;

  /// Ladt de foto-bytes van een `files/…`-ref (API.md §7).
  final Future<Uint8List?> Function(String ref)? photoLoader;

  /// Toonbare categorienaam (masterlist-lookup); `null` = onbekend.
  final String? categoryName;

  /// Geroepen op tikken (het detail-scherm; eigen én globale producten).
  final VoidCallback? onTap;

  /// Geroepen op "In de voorraad zetten" (eigen én globale producten:
  /// beide mogen voorraad-items zijn); `null` = géén actie.
  final VoidCallback? onAddToInventory;

  /// Geroepen op "Bewerk" (alleen eigen producten; `null` = catalogus).
  final VoidCallback? onEdit;

  /// Geroepen op "Verwijderen" (de pagina vraagt zelf om bevestiging);
  /// `null` = géén verwijderen-knop (catalogus).
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final storage = product.storage;
    final subtitle = [
      if (categoryName != null && categoryName!.isNotEmpty) categoryName,
      if (product.unit.isNotEmpty) product.unit,
    ].join(' · ');

    return AppCard(
      padding: const EdgeInsets.all(12),
      onTap: onTap,
      child: Row(
        children: [
          ProductPhotoTile(
            ref: product.photoRef,
            loader: photoLoader,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.outline),
                  ),
                if (storage != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    describeStorage(storage),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.outline,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onAddToInventory != null)
            IconButton(
              tooltip: 'In de voorraad zetten',
              icon: const Icon(Icons.add_shopping_cart_outlined),
              onPressed: onAddToInventory,
            ),
          if (onEdit != null)
            IconButton(
              tooltip: 'Product bewerken',
              icon: const Icon(Icons.edit_outlined),
              onPressed: onEdit,
            ),
          if (onDelete != null)
            IconButton(
              tooltip: 'Product verwijderen',
              icon: const Icon(Icons.delete_outline),
              onPressed: onDelete,
            ),
        ],
      ),
    );
  }
}
