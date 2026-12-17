import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_chip.dart';
import 'package:frontend/core/widgets/app_section_header.dart';
import 'package:frontend/features/settings/models/product.dart';
import 'package:frontend/features/settings/models/storage_location.dart';
import 'package:frontend/features/settings/widgets/allergen_icon.dart';

/// **Alleen-lezen** detail-scherm voor een product (API.md §4): foto,
/// naam, categorie + basis-eenheid, verpakkingsvarianten, allergenen en
/// de opslagregels.
///
/// Ontstaat bij het tikken op een kaart van [ProductsPage] — zowel een
/// **eigen** huishoud-product als een **globale** catalogus. Een
/// eigen product heeft daaronder een [onEdit]-knop (het bewerkings-
/// formulier); een globaal product is volledig alleen-lezen
/// (PATCH/DELETE op globale producten → `404`, API.md §4) — zelfde
/// conventie als [RecipeDetailSheet] (eigen → "Bewerk", globaal →
/// alleen-lezen).
class ProductDetailSheet extends StatelessWidget {
  const ProductDetailSheet({
    super.key,
    required this.product,
    required this.categoryName,
    required this.photoLoader,
    this.allergenNames = const <String, String>{},
    this.onEdit,
  });

  final Product product;

  /// Toonbare categorienaam (masterlist-lookup); `null` = onbekend.
  final String? categoryName;

  /// Laadt de foto-bytes van een `files/…`-ref (API.md §7).
  final Future<Uint8List?> Function(String ref)? photoLoader;

  /// Allergen-slug → toonbare naam (masterlist; best-effort — een
  /// ontbrekende naam toont de slug zelf).
  final Map<String, String> allergenNames;

  /// Geroepen op "Bewerk product" (alleen eigen producten; `null` =
  /// géén actie — globale catalogus-producten).
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = product;
    final subtitle = [
      if (categoryName != null && categoryName!.isNotEmpty) categoryName,
      if (p.unit.isNotEmpty) p.unit,
    ].join(' · ');

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: [
                // Foto (of fallback-icoon) bovenaan — zelfde patroon als
                // het detail-scherm van recepten.
                _DetailPhoto(
                  ref: p.photoRef,
                  loader: photoLoader,
                ),
                const SizedBox(height: 16),
                Text(
                  p.name,
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.outline),
                  ),
                ],
                if (p.allergens.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  AppSectionHeader(
                    title: 'Allergenen',
                    icon: Icons.health_and_safety_outlined,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final slug in p.allergens)
                        AppChip(
                          label: allergenNames[slug] ?? slug,
                          avatar: AllergenIcon(slug: slug, size: 14),
                        )
                    ],
                  ),
                ],
                if (p.units.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  AppSectionHeader(
                    title: 'Verpakkingen',
                    icon: Icons.inventory_2_outlined,
                    subtitle: 'Conversie naar de basis-eenheid '
                        '(${p.unit.isEmpty ? '—' : p.unit}).',
                  ),
                  const SizedBox(height: 8),
                  for (final (index, u) in p.units.indexed) ...[
                    if (index > 0) const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            u.name,
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        Text(
                          '=${_formatAmount(u.baseAmount)} ${u.baseUnit}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
                if (p.storage != null && p.storage!.hasRules) ...[
                  const SizedBox(height: 20),
                  AppSectionHeader(
                    title: 'Opslagregels',
                    icon: Icons.inventory_outlined,
                  ),
                  const SizedBox(height: 8),
                  for (final (index, line) in describeStorageLines(p.storage!).indexed) ...[
                    if (index > 0) const SizedBox(height: 6),
                    Text(
                      line,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: theme.colorScheme.outline),
                    ),
                  ],
                ],
              ],
            ),
          ),
          // Eigen product → "Bewerk product"; globaal product → géén
          // actie (alleen-lezen, API.md §4).
          if (onEdit != null)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Bewerk product'),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Een `num`-bedrag netjes opmaken (6.0 → "6", 1.5 → "1.5") —
  /// zelfde conventie als de recipe-quantity-opmaak.
  static String _formatAmount(num v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
}

/// Leesbare opslagregels (API.md §4), één regel per onderdeel:
/// "Voorkeur IJskast", "Kast: 3 maanden", "IJskast na openen: 7 dagen".
/// Deelbaar met de [describeStorage]-samenvatting op de kaart
/// (zelfde bron: [ProductStorage]).
List<String> describeStorageLines(ProductStorage storage) {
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
  return parts;
}

/// Breed foto-blok (of een herkenbaar fallback-icoon) bovenin het
/// detail-scherm — zelfde conventie als het receptdetail.
class _DetailPhoto extends StatelessWidget {
  const _DetailPhoto({required this.ref, required this.loader});

  final String? ref;
  final Future<Uint8List?> Function(String ref)? loader;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fallback = Container(
      height: 140,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Center(
        child: Icon(
          Icons.image_not_supported_outlined,
          size: 48,
          color: theme.colorScheme.outline,
        ),
      ),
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
