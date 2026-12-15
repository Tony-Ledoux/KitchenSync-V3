import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_card.dart';

import '../models/recipe.dart';

/// Receptfoto-tile: laadt de bytes via [loader] (`GET /files/{ref}`,
/// tenant-gescopet) en toont een fallback-icoon bij een afwezige foto of
/// een mislukte ophaling. Zelfde gedrag als het productfoto-tile
/// ([ProductPhotoTile] in de producten-feature), maar deelbaar binnen
/// deze feature (kaart én formulier).
class RecipePhotoTile extends StatelessWidget {
  const RecipePhotoTile({
    super.key,
    required this.ref,
    required this.loader,
    this.size = 48,
  });

  /// De `files/…`-ref (API.md §7); `null`/leeg = géén foto.
  final String? ref;

  /// Laadt de bytes van een ref (API.md §7).
  final Future<Uint8List?> Function(String ref)? loader;

  /// Kantlengte (px) van het vierkant.
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Widget fallback = Icon(
      Icons.restaurant_menu_outlined,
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

/// Eén recept in de lijst: hoofd-foto (of fallback-icoon), naam,
/// samenvattende meta-regel (porties · tijden · ingrediënten) en de
/// acties: **eigen** recept → tikken = detail-scherm + "Bewerk" +
/// verwijderen; **globaal** recept → tikken = detail-scherm + "Kopieer"
/// (fork naar het eigen huishouden).
///
/// De acties (bewerken/verwijderen/forken, bevestiging, API-calls) blijven
/// op de roepende pagina via de callbacks — zelfde patroon als
/// [ProductCard].
class RecipeCard extends StatelessWidget {
  const RecipeCard({
    super.key,
    required this.recipe,
    required this.photoLoader,
    required this.productNames,
    this.onTap,
    this.onEdit,
    this.onDelete,
    this.onFork,
  });

  final Recipe recipe;

  /// Laadt de foto-bytes van een `files/…`-ref (API.md §7).
  final Future<Uint8List?> Function(String ref)? photoLoader;

  /// Ingrediënt-`productId` → toonbare naam (best-effort; afwezig =
  /// de id zelf).
  final Map<String, String> productNames;

  /// Geroepen op tikken (detail-scherm; eigen én globale recepten).
  final VoidCallback? onTap;

  /// Geroepen op "Bewerk" (alleen eigen recepten).
  final VoidCallback? onEdit;

  /// Geroepen op "Recept verwijderen" (alleen eigen recepten).
  final VoidCallback? onDelete;

  /// Geroepen op "Kopieer" (alleen globale recepten).
  final VoidCallback? onFork;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meta = metaLine(recipe);
    final isGlobal = recipe.global;
    final firstIngredientName = recipe.ingredients.isEmpty
        ? null
        : recipe.ingredients.first.displayLabel(
            recipe.ingredients.first.productId == null
                ? null
                : productNames[recipe.ingredients.first.productId!]);

    return AppCard(
      padding: const EdgeInsets.all(12),
      onTap: onTap,
      child: Row(
        children: [
          RecipePhotoTile(
            ref: recipe.mainPhotoRef ??
                (recipe.photoRefs.isEmpty ? null : recipe.photoRefs.first.ref),
            loader: photoLoader,
            size: 56,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        recipe.name,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (recipe.category != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          recipeCategoryLabels[recipe.category] ??
                              recipe.category!,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                    if (recipe.originRecipeId != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'gekopieerd',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                  ],
                ),
                if (meta.isNotEmpty)
                  Text(
                    meta,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.outline),
                  ),
                if (firstIngredientName != null)
                  Text(
                    'o.a. $firstIngredientName',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.outline,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
              ],
            ),
          ),
          if (!isGlobal) ...[
            IconButton(
              tooltip: 'Recept bewerken',
              icon: const Icon(Icons.edit_outlined),
              onPressed: onEdit,
            ),
            IconButton(
              tooltip: 'Recept verwijderen',
              icon: const Icon(Icons.delete_outline),
              onPressed: onDelete,
            ),
          ]
          else
            OutlinedButton.icon(
              onPressed: onFork,
              icon: const Icon(Icons.content_copy, size: 18),
              label: const Text('Kopieer'),
            ),
        ],
      ),
    );
  }

  /// "4 porties · prep 20 min + bakken 90 min · 5 ingrediënten" —
  /// gedeeld met het detail-scherm ([RecipeDetailSheet]).
  static String metaLine(Recipe r) {
    final parts = <String>[];
    final portions = r.portions;
    if (portions != null) {
      parts.add(portions == 1 ? '1 portie' : '$portions porties');
    }
    final times = <String>[];
    if (r.prepMinutes != null) times.add('prep ${r.prepMinutes} min');
    if (r.cookMinutes != null) times.add('bakken ${r.cookMinutes} min');
    if (times.isNotEmpty) parts.add(times.join(' + '));
    final n = r.ingredients.length;
    if (n > 0) parts.add(n == 1 ? '1 ingrediënt' : '$n ingrediënten');
    return parts.join(' · ');
  }
}
