import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_chip.dart';
import 'package:frontend/core/widgets/app_section_header.dart';
import 'package:frontend/features/settings/widgets/allergen_icon.dart';

import '../models/recipe.dart';
import 'recipe_card.dart';

/// **Alleen-lezen** detail-scherm voor een recept (API.md §4): hoofd-foto,
/// naam, beschrijving, meta-regel, **allergenen** (de unie over de
/// ingrediënten, uit de productcatalogus), ingrediënten (naam +
/// hoeveelheid + eenheid) en de bereidingsstappen.
///
/// Ontstaat bij het tikken op een kaart van [RecipesPage] (zowel
/// "Mijn recepten" als "Catalogus"). De acties blijven op de roepende
/// pagina: een **globaal** recept → [onFork] (`POST /recipes/{id}/fork`,
/// zelfde callback als de "Kopieer"-knop op [RecipeCard]); een
/// **eigen** recept → [onEdit] (het bewerkingsformulier). Ingrediënt-
/// labels komen uit [productNames] (best-effort; onoplosbare ids tonen
/// de id zelf — zelfde conventie als [RecipeCard]).
class RecipeDetailSheet extends StatelessWidget {
  const RecipeDetailSheet({
    super.key,
    required this.recipe,
    required this.photoLoader,
    required this.productNames,
    this.allergens = const <String>[],
    this.allergenNames = const <String, String>{},
    this.onFork,
    this.onEdit,
  });

  final Recipe recipe;

  /// Laadt de foto-bytes van een `files/…`-ref (API.md §7).
  final Future<Uint8List?> Function(String ref)? photoLoader;

  /// Ingrediënt-`productId` → toonbare naam (best-effort).
  final Map<String, String> productNames;

  /// Allergenen in het recept (EU-14-slugs uit de productcatalogus;
  /// de unie over alle ingrediënten, reeds uniek — zie [RecipesPage]).
  /// `[]` = géén allergenen-sectie.
  final List<String> allergens;

  /// Allergen-slug → toonbare naam (masterlist; best-effort — een
  /// ontbrekende naam toont de slug zelf).
  final Map<String, String> allergenNames;

  /// Geroepen op "Kopieer" (alleen globale recepten; `null` = géén actie).
  final VoidCallback? onFork;

  /// Geroepen op "Bewerk" (alleen eigen recepten; `null` = géén actie).
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = recipe;
    final meta = RecipeCard.metaLine(r);

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: [
                // Hoofd-foto (of galerij-tile) bovenaan — breed, leesbaar.
                _DetailPhoto(
                  ref: r.mainPhotoRef ??
                      (r.photoRefs.isEmpty ? null : r.photoRefs.first.ref),
                  loader: photoLoader,
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        r.name,
                        style: theme.textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (r.originRecipeId != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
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
                if (r.description != null && r.description!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    r.description!,
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    meta,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.outline),
                  ),
                ],
                if (allergens.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  AppSectionHeader(
                    title: 'Allergenen',
                    icon: Icons.health_and_safety_outlined,
                    subtitle:
                        'Afgeleid uit de ingrediënten van dit recept.',
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final slug in allergens)
                        AppChip(
                          label: allergenNames[slug] ?? slug,
                          avatar: AllergenIcon(slug: slug, size: 14),
                        )
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                AppSectionHeader(
                  title: 'Ingrediënten',
                  icon: Icons.shopping_basket_outlined,
                ),
                const SizedBox(height: 8),
                if (r.ingredients.isEmpty)
                  _EmptyNote('Dit recept heeft geen ingrediënten.')
                else
                  for (final (index, i) in r.ingredients.indexed) ...[
                    if (index > 0) const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            i.displayLabel(
                                i.productId == null ? null : productNames[i.productId!]),
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        Text(
                          '${_formatQuantity(i.quantity)} ${i.unit}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                      ],
                    ),
                  ],
                const SizedBox(height: 20),
                AppSectionHeader(
                  title: 'Bereidingsstappen',
                  icon: Icons.playlist_add_check,
                ),
                const SizedBox(height: 8),
                if (r.steps.isEmpty)
                  const _EmptyNote('Dit recept heeft geen stappen.')
                else
                  for (final (index, step) in r.steps.indexed) ...[
                    if (index > 0) const SizedBox(height: 6),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 28,
                          child: Text(
                            '${index + 1}.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.outline,
                            ),
                          ),
                        ),
                        Expanded(child: Text(step)),
                      ],
                    ),
                  ],
              ],
            ),
          ),
          // Eigen recept → "Bewerk"; globaal recept → "Kopieer" (fork).
          // Ze sluiten elkaar uit (een recept is of het eigen of globaal).
          if (onFork != null || onEdit != null)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  onPressed: onFork ?? onEdit,
                  icon: Icon(
                    onFork != null
                        ? Icons.content_copy
                        : Icons.edit_outlined,
                    size: 18,
                  ),
                  label: Text(
                    onFork != null
                        ? 'Kopieer naar mijn recepten'
                        : 'Bewerk recept',
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Een `double`-hoeveelheid netjes opmaken (800.0 → "800",
  /// 1.5 → "1.5") — zelfde conventie als het recept-formulier.
  static String _formatQuantity(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
}

/// Breed foto-blok (of een herkenbaar fallback-icoon) bovenin het
/// detail-scherm.
class _DetailPhoto extends StatelessWidget {
  const _DetailPhoto({required this.ref, required this.loader});

  final String? ref;
  final Future<Uint8List?> Function(String ref)? loader;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = ref;
    final l = loader;
    if (r == null || r.isEmpty || l == null) {
      return Container(
        height: 140,
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Center(
          child: Icon(
            Icons.restaurant_menu_outlined,
            size: 48,
            color: theme.colorScheme.outline,
          ),
        ),
      );
    }
    return FutureBuilder<Uint8List?>(
      future: l(r),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) {
          // Foto afwezig/ongeladen: hetzelfde neutrale blok.
          return Container(
            height: 140,
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(
              child: Icon(
                Icons.restaurant_menu_outlined,
                size: 48,
                color: theme.colorScheme.outline,
              ),
            ),
          );
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(
            bytes,
            height: 140,
            width: double.infinity,
            fit: BoxFit.cover,
          ),
        );
      },
    );
  }
}

/// Kleine neutrale leeg-aanduiding (géén `AppEmptyState` — die is voor
/// pagina's, dit is een sectie-inhoud).
class _EmptyNote extends StatelessWidget {
  const _EmptyNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.bodySmall
          ?.copyWith(color: theme.colorScheme.outline),
    );
  }
}
