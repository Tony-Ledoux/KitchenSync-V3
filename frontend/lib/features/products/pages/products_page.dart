import 'dart:async';

import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_confirm_dialog.dart';
import 'package:frontend/core/widgets/app_empty_state.dart';
import 'package:frontend/core/widgets/app_error_retry.dart';
import 'package:frontend/core/widgets/app_loading_view.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/files/services/file_service.dart';
import 'package:frontend/features/products/services/household_product_service.dart';
import 'package:frontend/features/products/widgets/product_card.dart';
import 'package:frontend/features/products/widgets/product_form_sheet.dart';
import 'package:frontend/features/settings/models/product.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';

/// Producten-tab (API.md §4, v0.1.15/16): de **huishoud-eigen** producten
/// van het actieve huishouden.
///
/// - **Lijst** met foto-tile, naam, categorie + eenheid en de
///   opslagregels-samenvatting — elke product in een [ProductCard].
/// - **Toevoegen/bewerken** via [ProductFormSheet] (naam, categorie,
///   eenheid, foto, allergenen, bewaarregels).
/// - **Verwijderen** met bevestigingsdialoog ([AppConfirmDialog]); de
///   server doet een **soft-delete** (opgeslagen referenties drijven niet).
/// - Lading-/fout-/leeg-states via de core-widgets [AppLoadingView],
///   [AppErrorRetry] en [AppEmptyState].
///
/// **Catalogus-segment:** de globale (ge-seedde) catalogus via
/// [ProductCatalogService] — alleen-lezen kaarten (géén
/// bewerken/verwijderen; de server antwoordt daar `404` op, API.md §4),
/// mét foto-tile (de ge-seedde catalogus-tegels).
///
/// Tab-content van [HomeScaffold] (geen eigen `Scaffold`): de
/// "Product toevoegen"-FAB is een [Stack]-overleg, want de
/// Scaffold-balken (AppBar/`NavigationBar`) zijn van het frame.
///
/// De tenant-context (`householdId`) komt uitsluitend uit de
/// gateway-headers (AGENTS.md) — de body's bevatten die nooit.
class ProductsPage extends StatefulWidget {
  const ProductsPage({super.key, required this.auth});

  final AuthService auth;

  @override
  State<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends State<ProductsPage> {
  late final HouseholdProductService _products =
      HouseholdProductService(widget.auth.api);
  late final ProductCatalogService _catalog =
      ProductCatalogService(widget.auth.api);
  late final AllergenMasterService _allergens =
      AllergenMasterService(widget.auth.api);
  late final FileService _files = FileService(widget.auth.api);

  /// Segment: `0` = "Mijn producten" (huishoud-eigen, edit/delete),
  /// `1` = "Catalogus" (globale, ge-seedde producten, alleen-lezen).
  int _tab = 0;

  // ── Filters (naam + categorie, server-side — API.md §4) ─────────────
  /// Server-side naam-zoekveld; de invoer wordt gedebounced (350 ms)
  /// vóórdat de lopende segment-lijst wordt herladen.
  final TextEditingController _search = TextEditingController();

  Timer? _searchTimer;

  /// Geselecteerde categorie-id (masterlist); `null` = "Alle".
  String? _categoryId;

  /// Categorie-masterlist (best-effort — bij een laadfout blijven de
  /// chips verborgen; het filter zelf blijft beschikbaar via de API).
  List<ProductCategory> _categories = const [];

  /// `true` als er een naam- of categorie-filter actief is — voor de
  /// leeg-state-boodschap ("geen resultaten" i.p.v. "nog geen producten").
  bool get _filtering =>
      _search.text.trim().isNotEmpty || _categoryId != null;

  static const Duration _searchDebounce = Duration(milliseconds: 350);

  List<Product> _items = const [];
  bool _loading = true;
  Object? _loadError;

  /// Catalogus-segment: globale producten (ge-seed: 32 — één page van
  /// 100 dekt de volledige lijst; server-side paginatie blijft correct).
  List<Product> _globalItems = const [];
  bool _globalLoading = true;
  Object? _globalError;

  @override
  void initState() {
    super.initState();
    _load();
    _loadGlobal();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// Gedebounced herladen van het **actieve** segment: één request per
  /// pauze in de invoer (zelfde patroon als [ProductPickerSheet]).
  void _searchChanged(String _) {
    _searchTimer?.cancel();
    _searchTimer = Timer(_searchDebounce, _reloadActive);
  }

  /// Categorie-chip: opnieuw-tikken op de actieve chip (of op "Alle")
  /// schakelt het filter uit.
  void _toggleCategory(String id) {
    setState(() {
      _categoryId = _categoryId == id ? null : id;
    });
    _reloadActive();
  }

  /// Het actieve segment opnieuw laden (met de actieve filters).
  void _reloadActive() {
    if (_tab == 0) {
      _load();
    } else {
      _loadGlobal();
    }
  }

  /// `GET /recipes/products?scope=household&search=&category=`
  /// (server-side filters, API.md §4; + de categorie-masterlist voor
  /// de chips, best-effort). `true` = gelukt.
  Future<bool> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final results = await Future.wait([
        _products.listHousehold(
          search: _search.text,
          categoryId: _categoryId,
        ),
        _categories.isEmpty
            ? _catalog
                .listCategories()
                .catchError((_) => <ProductCategory>[])
            : Future.value(_categories),
      ]);
      if (!mounted) return false;
      setState(() {
        _items = results[0] as List<Product>;
        _categories = results[1] as List<ProductCategory>;
        _loading = false;
      });
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() {
        _loadError = e;
        _loading = false;
      });
      return false;
    }
  }

  /// `GET /recipes/products?scope=global&search=&category=` (API.md §4)
  /// — de volledige ge-seedde catalogus in één page (size 100 =
  /// server-max), met de actieve filters.
  Future<bool> _loadGlobal() async {
    setState(() {
      _globalLoading = true;
      _globalError = null;
    });
    try {
      final page = await _catalog.listGlobalProducts(
        size: 100,
        search: _search.text,
        categoryId: _categoryId,
      );
      if (!mounted) return false;
      setState(() {
        _globalItems = page.content;
        _globalLoading = false;
      });
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() {
        _globalError = e;
        _globalLoading = false;
      });
      return false;
    }
  }

  String _message(Object e) {
    if (e is ApiException) return e.message;
    if (e is NetworkException) return e.message;
    return 'De producten konden niet geladen worden.';
  }

  // ── Acties ───────────────────────────────────────────────────────────

  /// Form-sheet (nieuw product of wijzigen); de sheet pop't `true` na
  /// succes — daarna verversen en bevestigen.
  Future<void> _openForm({Product? product}) async {
    final created = product == null;
    // Categorie-masterlist voor de dropdown (cache per sessie; best-effort
    // — bij een laadfout opent de sheet met een lege lijst).
    List<ProductCategory> categories = const [];
    try {
      categories = await _catalog.listCategories();
    } catch (_) {
      // bij een laadfout: de dropdown blijft leeg.
    }
    if (!mounted) return;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => ProductFormSheet(
        service: _products,
        categories: categories,
        allergenService: _allergens,
        files: _files,
        pickPhoto: imagePickerPickPhoto,
        product: product,
      ),
    );
    if (ok != true || !mounted) return;
    if (await _load() && mounted) {
      AppSnackbar.showSuccess(
          context, created ? 'Product toegevoegd.' : 'Product bijgewerkt.');
    }
  }

  /// Bevestigingsdialoog vóór `DELETE /recipes/products/{id}` (soft-delete
  /// — serverzijde; opgeslagen referenties blijven geldig).
  Future<void> _confirmDelete(Product product) async {
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Product verwijderen?',
      message:
          '"${product.name}" wordt uit dit huishouden verwijderd. '
          'Recepten en voorraad die het product refereren blijven intact.',
      confirmLabel: 'Verwijderen',
      danger: true,
    );
    if (!confirmed) return;

    final photoRef = product.photoRef;
    try {
      await _products.remove(product.id);
    } on ApiException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, e.message);
      return;
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(
          context, 'Verwijderen mislukte. Probeer het opnieuw.');
      return;
    }
    // Best-effort opruimen van het foto-bestand (API.md §7): de
    // product-verwijdering is de bron van waarheid, een verweesd
    // bestand is hooguit een kleine opslag-kost.
    if (photoRef != null && photoRef.isNotEmpty) {
      unawaited(_files.deleteFile(photoRef).catchError((_) {}));
    }
    if (!mounted) return;
    if (await _load() && mounted) {
      AppSnackbar.showSuccess(context, '"${product.name}" verwijderd.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isHousehold = _tab == 0;

    final Widget content;
    if (isHousehold) {
      if (_loading) {
        content = const AppLoadingView();
      } else if (_loadError != null) {
        content = AppErrorRetry(
          message: _message(_loadError!),
          onRetry: _load,
        );
      } else if (_items.isEmpty) {
        content = _filtering
            ? const AppEmptyState(
                icon: Icons.search_off,
                title: 'Geen producten gevonden.',
                subtitle: 'Pas de zoekterm of de categorie aan.',
              )
            : const AppEmptyState(
                icon: Icons.category,
                title: 'Nog geen eigen producten.',
                subtitle:
                    'Voeg producten toe die speciaal voor dit huishouden '
                    'relevant zijn — met bewaarregels en, optioneel, een foto.',
              );
      } else {
        content = ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          itemCount: _items.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) => ProductCard(
            product: _items[index],
            photoLoader: _files.fileBytes,
            categoryName: _catalog.categoryName(_items[index].category),
            onEdit: () => _openForm(product: _items[index]),
            onDelete: () => _confirmDelete(_items[index]),
          ),
        );
      }
    } else {
      if (_globalLoading) {
        content = const AppLoadingView();
      } else if (_globalError != null) {
        content = AppErrorRetry(
          message: _message(_globalError!),
          onRetry: _loadGlobal,
        );
      } else if (_globalItems.isEmpty) {
        content = _filtering
            ? const AppEmptyState(
                icon: Icons.search_off,
                title: 'Geen producten gevonden.',
                subtitle: 'Pas de zoekterm of de categorie aan.',
              )
            : const AppEmptyState(
                icon: Icons.storefront_outlined,
                title: 'De catalogus is (nog) leeg.',
                subtitle: 'Globale producten verschijnen hier zodra ze zijn '
                    'toegevoegd.',
              );
      } else {
        // Alleen-lezen: [ProductCard] zónder onEdit/onDelete (server-zijde:
        // PATCH/DELETE op globale producten → 404, API.md §4).
        content = ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          itemCount: _globalItems.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) => ProductCard(
            product: _globalItems[index],
            photoLoader: _files.fileBytes,
            categoryName: _catalog.categoryName(_globalItems[index].category),
          ),
        );
      }
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(
                value: 0,
                icon: Icon(Icons.inventory_2_outlined),
                label: Text('Mijn producten'),
              ),
              ButtonSegment(
                value: 1,
                icon: Icon(Icons.storefront_outlined),
                label: Text('Catalogus'),
              ),
            ],
            selected: {_tab},
            onSelectionChanged: (selection) {
              setState(() => _tab = selection.first);
              // De actieve filters gelden voor beide segmenten — het
              // nieuw-actieve segment herladen zodat die direct kloppen.
              _reloadActive();
            },
          ),
        ),
        // Filters (naam + categorie) — server-side, beide segmenten
        // (API.md §4): dezelfde zoekvelden als [ProductPickerSheet].
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: AppTextField(
            controller: _search,
            label: 'Zoeken',
            icon: Icons.search,
            hint: 'Bijv. kaas of rijst',
            onChanged: _searchChanged,
          ),
        ),
        if (_categories.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
            child: SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: const Text('Alle'),
                      selected: _categoryId == null,
                      onSelected: (_) {
                        // Alleen actief als er daadwerkelijk een
                        // categorie geselecteerd is (anders is "Alle"
                        // al de actieve staat).
                        if (_categoryId != null) {
                          _toggleCategory(_categoryId!);
                        }
                      },
                    ),
                  ),
                  for (final c in _categories)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text(c.name),
                        selected: _categoryId == c.id,
                        onSelected: (_) => _toggleCategory(c.id),
                      ),
                    ),
                ],
              ),
            ),
          ),
        Expanded(
          child: Stack(
            children: [
              content,
              // FAB alleen in het eigen-producten-segment: toevoegen is
              // een huishoud-operatie (de catalogus is globale,
              // alleen-lezen seed-data). FAB als Stack-overleg: de
              // tab-content heeft géén eigen Scaffold (de balken zijn
              // van [HomeScaffold]).
              if (isHousehold && !_loading && _loadError == null)
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: FloatingActionButton.extended(
                    onPressed: () => _openForm(),
                    icon: const Icon(Icons.add),
                    label: const Text('Product toevoegen'),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
