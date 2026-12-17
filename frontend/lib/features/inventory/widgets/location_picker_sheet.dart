import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_picker_row.dart';
import 'package:frontend/features/settings/models/product.dart';
import 'package:frontend/features/settings/models/storage_location.dart';

/// Opslaglocatie-keuze als bottom sheet (API.md §6) — gebruikt door de
/// toevoegen-sheet, het verplaatsen-flow en het splitsen-flow.
///
/// **3-niveau hints (v0.1.29)**, alleen als [product] opslagregels heeft
/// (`Product.storage` uit API.md §4):
/// - **Aanbevolen** (groene check): locatietype = `storage.preferred`;
/// - **Toegestaan** (neutraal): type staat in de `closed`/`open`-regels;
/// - **Niet-aanbevolen** (ⓘ amber): géén regel voor dit type — de server
///   staat het wel toe (stock-service is product-agnostisch), dus dit is
///   een **client-side hint**, géén blokkering.
///
/// Bovenaan staat altijd **Inname** (nog niet weggelaten, v0.1.18) —
/// retour `null`. De rest retourneert de gekozen locatie-id.
class LocationPickerSheet extends StatelessWidget {
  const LocationPickerSheet({
    super.key,
    required this.locations,
    this.product,
    this.currentLocationId,
  });

  /// De opslaglocaties van het actieve huishouden (`GET /stock/locations`).
  final List<StorageLocation> locations;

  /// Het product waarvoor gekozen wordt — levert de opslagregels voor de
  /// hints; `null` (eigen item) = géén hints.
  final Product? product;

  /// De huidige locatie van het item (wordt gemarkeerd); `null` = Inname.
  final String? currentLocationId;

  /// Sentinel voor de **Inname** (staging): pop-paad is een lege string
  /// (géén echte locatie-id), zodat "Inname kiezen" onderscheidbaar is
  /// van "geannuleerd" (swipe weg = `null`).
  static const String inname = '';

  /// Toont de sheet en retourneert: de locatie-id, [inname] (= `''`) voor
  /// Inname, of `null` bij annuleren (geen keuze gemaakt).
  static Future<String?> show(
    BuildContext context, {
    required List<StorageLocation> locations,
    Product? product,
    String? currentLocationId,
  }) {
    return showModalBottomSheet<String?>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => LocationPickerSheet(
        locations: locations,
        product: product,
        currentLocationId: currentLocationId,
      ),
    );
  }

  /// Hint-niveau per locatie (zie klas-dokumentatie): 1 = aanbevolen,
  /// 2 = toegestaan, 3 = niet-aanbevolen. Zonder product = 2 overal.
  int _level(StorageLocation location) {
    final storage = product?.storage;
    if (storage == null || !storage.hasRules) return 2;
    if (storage.preferred == location.type) return 1;
    final closed = storage.closed[location.type];
    final open = storage.open?[location.type];
    final hasRule =
        (closed != null && closed.isNotEmpty) || (open != null && open.isNotEmpty);
    return hasRule ? 2 : 3;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasHints = product?.storage != null &&
        (product!.storage?.hasRules ?? false);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Kies een opslaglocatie',
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (hasHints) ...[
            const SizedBox(height: 4),
            Text(
              'Hints op basis van de opslagregels van ${product!.name} — '
              'keuze blijft altijd mogelijk.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          ],
          const SizedBox(height: 8),
          // Inname (staging, v0.1.18): geen locatie — nog niet weggelaten.
          _Row(
            icon: Icons.storefront_outlined,
            title: 'Inname — nog niet weggelaten',
            subtitle: 'Bijv. net uit de winkel; zet het binnen 2 uur weg '
                'als het bederft.',
            selected: currentLocationId == null,
            onTap: () => Navigator.of(context).pop(inname),
          ),
          for (final location in locations)
            _Row(
              icon: location.type.icon,
              title: location.name,
              subtitle: _locationSubtitle(location, _level(location), hasHints),
              selected: currentLocationId == location.id,
              onTap: () => Navigator.of(context).pop(location.id),
            ),
        ],
      ),
    );
  }

  String _locationSubtitle(
      StorageLocation location, int level, bool hasHints) {
    final base = location.physicalLocation.isEmpty
        ? location.type.label
        : '${location.type.label} · ${location.physicalLocation}';
    if (!hasHints) return base;
    final suffix = switch (level) {
      1 => 'Aanbevolen',
      2 => 'Toegestaan',
      _ => 'Niet-aanbevolen',
    };
    return '$base — $suffix';
  }
}

/// Eén rij in de picker: icoon + titel + subtitle (daarin de 3-niveau
/// hint) en de selectie-indicator rechts.
class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppPickerRow(
      title: title,
      subtitle: subtitle,
      leading: Icon(icon),
      selected: selected,
      onTap: onTap,
    );
  }
}
