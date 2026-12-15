import 'dart:async';

import 'package:flutter/material.dart';

import 'package:frontend/core/widgets/app_form_sheet.dart';
import 'package:frontend/features/files/services/file_service.dart';
import 'package:frontend/features/products/widgets/product_card.dart';
import 'package:frontend/features/settings/models/product.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';

/// Ingrediënt-picker (API.md §4: ingrediënt = catalogus-product +
/// hoeveelheid + eenheid): bottom sheet met een **live** zoekveld
/// (350 ms-debounce, zelfde conventie als de profiel-picker) en een
/// lijst producten.
///
/// **Zowel globale (ge-seedde) als eigen huishoud-producten** verschijnen:
/// `GET /recipes/products` zonder `scope` (de server houdt andermans
/// huishoudens uit — tenancy, API.md §4). Elke rij toont de productfoto
/// ([FileService.fileBytes], fallback-icoon bij afwezigheid) + de
/// basis-eenheid.
///
/// Retourneert het gekozen [Product] (naam + basis-eenheid worden in het
/// recept-formulier gebruikt); `null` = geannuleerd.
class IngredientPickerSheet extends StatefulWidget {
  const IngredientPickerSheet({
    super.key,
    required this.catalog,
    required this.files,
  });

  final ProductCatalogService catalog;

  /// Foto-bytes van een product-`photoRef` (API.md §7); de rij-tiles
  /// tonen de productfoto (fallback-icoon bij een afwezige/mislukte).
  final FileService files;

  @override
  State<IngredientPickerSheet> createState() => _IngredientPickerSheetState();
}

class _IngredientPickerSheetState extends State<IngredientPickerSheet> {
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;

  List<Product> _items = const [];
  bool _loading = true;
  bool _loadError = false;

  @override
  void initState() {
    super.initState();
    _load('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// Live-zoek: 350 ms-debounce op elke invoer (géén request per
  /// toetsaanslag); [onSubmitted] triggert dezelfde timer.
  void _scheduleLoad(String query) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _load(query));
  }

  Future<void> _load(String query) async {
    final q = query.trim();
    setState(() {
      _loading = true;
      _loadError = false;
    });
    try {
      final page = await widget.catalog
          .listProducts(search: q.isEmpty ? null : q);
      if (!mounted) return;
      setState(() {
        _items = page.content;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _items = const [];
        _loading = false;
        _loadError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppFormSheet(
      title: 'Ingrediënt kiezen',
      subtitle: 'Kies een product (globale catalogus of eigen producten) — '
          'de hoeveelheid en eenheid vul je in het recept in.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _search,
            decoration: InputDecoration(
              hintText: 'Zoek op naam…',
              prefixIcon: const Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
            onChanged: _scheduleLoad,
            onSubmitted: _scheduleLoad,
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_loadError)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'De producten konden niet geladen worden. Probeer opnieuw.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.error),
              ),
            )
          else if (_items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'Geen producten gevonden.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
            )
          else
            SizedBox(
              height: 320,
              child: ListView.separated(
                itemCount: _items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 4),
                itemBuilder: (context, index) {
                  final product = _items[index];
                  return ListTile(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                    leading: ProductPhotoTile(
                      ref: product.photoRef,
                      loader: widget.files.fileBytes,
                      size: 40,
                    ),
                    title: Text(product.name),
                    subtitle: product.unit.isEmpty
                        ? null
                        : Text('eenheid: ${product.unit}'),
                    onTap: () => Navigator.of(context).pop(product),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
