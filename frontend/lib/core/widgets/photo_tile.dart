import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Foto-tile (of een herkenbaar fallback-icoon) — de app-brede eenheid
/// voor "foto weergeven" (receptdetail, productdetail, product-picklist).
///
/// Twee vormen:
/// - [size] = vierkante tile (bv. 28px in een lijstrij);
/// - [height] = breed blok (bv. 140px bovenin een detail-scherm).
///
/// De bytes worden via [loader] opgehaald (`GET /files/{ref}`); bij een
/// afwezige `ref`, een ontbrekende [loader] (tests) of een lege/mislukte
/// ophaling toont de tile een neutraal fallback-icoon in plaats van een
/// kapotte afbeelding.
class PhotoTile extends StatelessWidget {
  const PhotoTile({
    super.key,
    required this.ref,
    this.loader,
    this.size,
    this.height,
    this.radius = 12,
    this.fallbackIcon = Icons.image_not_supported_outlined,
  });

  /// `files/…`-ref (API.md §7); `null`/leeg = geen foto.
  final String? ref;

  /// Ladt de foto-bytes voor een ref; `null` = altijd fallback.
  final Future<Uint8List?> Function(String ref)? loader;

  /// Vierkante tile (width = height = [size]).
  final double? size;

  /// Breed blok (width = infinity).
  final double? height;

  /// Hoekstraal van het (beklede) blok; irrelevant voor een kleine tile.
  final double radius;

  /// Fallback-icoon (bv. `Icons.restaurant_menu_outlined` voor recepten).
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fallback = size != null
        ? Icon(
            fallbackIcon,
            size: (size ?? 28) * 0.65,
            color: theme.colorScheme.outline,
          )
        : Container(
            height: height ?? 140,
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(radius),
            ),
            child: Center(
              child: Icon(
                fallbackIcon,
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
        final image = Image.memory(
          bytes,
          fit: BoxFit.cover,
          // breedte/hoogte per vorm
          width: size ?? double.infinity,
          height: size ?? height ?? 140,
        );
        if (size != null) return image;
        return ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: image,
        );
      },
    );
  }
}
