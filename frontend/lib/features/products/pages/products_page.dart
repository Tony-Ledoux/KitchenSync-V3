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
import 'package:frontend/features/inventory/services/inventory_service.dart';
import 'package:frontend/features/inventory/widgets/add_item_sheet.dart';
import 'package:frontend/features/products/services/household_product_service.dart';
import 'package:frontend/features/products/widgets/product_card.dart';
import 'package:frontend/features/products/widgets/product_detail_sheet.dart';
import 'package:frontend/features/products/widgets/product_form_sheet.dart';
import 'package:frontend/features/recipes/services/recipe_service.dart';
import 'package:frontend/features/settings/models/product.dart';
import 'package:frontend/features/settings/models/storage_location.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/services/storage_location_service.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';

/// Producten-tab (API.md §4, v0.1.15/16): **één gecombineerde lijst** met
/// de eigen huishoud-producten én de globale (ge-seedde) catalogus.
///
/// - **Lijst** met foto-tile, naam, categorie + eenheid en de
///   opslagregels-samenvatting — elk product in een [ProductCard].
/// - **Tik op een kaart** = het detail-scherm ([ProductDetailSheet]):
///   foto, allergenen, verpakkingsvarianten en opslagregels.
/// - **Eigen producten** (`global == false`): "Bewerk" (form-sheet) en
///   "Verwijderen" (bevestigingsdialoog, server-side **soft-delete**).
/// - **Globale catalogus-producten** (`global == true`): alleen-lezen —
///   géén acties; de server antwoordt daar `404` op PATCH/DELETE (API.md §4).
/// - Lading-/fout-/leeg-states via de core-widgets [AppLoadingView],
///   [AppErrorRetry] en [AppEmptyState].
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

  /// "In de voorraad zetten" (kaart-actie): de voorraad-sheet opent in
  /// de Product-modus met dit product al toegepast.
  late final InventoryService _inventory =
      InventoryService(widget.auth.api);
  late final RecipeService _recipes = RecipeService(widget.auth.api);
  late final StorageLocationService _locationsSvc =
      StorageLocationService(widget.auth.api);

  // ── Filters (naam + categorie, server-side — API.md §4) ─────────────
  /// Server-side naam-zoekveld; de invoer wordt gedebounced (350 ms)
  /// vóórdat de lijst wordt herladen.
  final TextEditingController _search = TextEditingController();

  Timer? _searchTimer;

  /// Geselecteerde categorie-id in de dropdown (masterlist);
  /// `null` = "Alle".
  String? _categoryId;

  /// Apart filter-item "Persoonlijk": alleen de eigen huishoud-producten —
  /// de globale catalogus wordt server-side weggefilterd (API.md §4:
  /// `scope=household`; de paginatie-tellers blijven correct).
  bool _personal = false;

  /// Categorie-masterlist (best-effort — bij een laadfout blijft de
  /// dropdown verborgen; het filter zelf blijft beschikbaar via de API).
  List<ProductCategory> _categories = const [];

  /// `true` als er een naam-, categorie- of scope-filter actief is —
  /// voor de leeg-state-boodschap ("geen resultaten" i.p.v.
  /// "nog geen producten").
  bool get _filtering =>
      _search.text.trim().isNotEmpty || _categoryId != null || _personal;

  static const Duration _searchDebounce = Duration(milliseconds: 350);

  /// Gecombineerde lijst (eigen + globale producten, één server-call
  /// zonder `scope` — API.md §4).
  List<Product> _items = const [];
  bool _loading = true;
  Object? _loadError;

  /// Allergen-slug → naam (masterlist; best-effort — het detail-scherm
  /// toont bij een mislukte ophaling de slug zelf).
  Map<String, String> _allergenNames = const {};

  @override
  void initState() {
    super.initState();
    _load();
    _loadAllergenNames();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// Gedebounced herladen van de lijst (zelfde patroon als
  /// [ProductPickerSheet]).
  void _searchChanged(String _) {
    _searchTimer?.cancel();
    _searchTimer = Timer(_searchDebounce, _load);
  }

  /// Dropdown-selectie (categorie of "Alle") — `null` = "Alle"
  /// (geen filter).
  void _onCategoryChanged(String? value) {
    setState(() => _categoryId = value);
    _load();
  }

  /// "Persoonlijk"-chip (apart filter-item, níét in de dropdown):
  /// togt de scope-filter aan/uit — globale catalogus weggefilterd.
  void _togglePersonal() {
    setState(() => _personal = !_personal);
    _load();
  }

  /// Allergen-masterlist (slug → naam, API.md §4) — best-effort: een
  /// mislukte ophaling mag de pagina niet breken (het detail-scherm
  /// toont dan de slugs zelf).
  Future<void> _loadAllergenNames() async {
    try {
      final list = await _allergens.listAllergens();
      if (!mounted) return;
      setState(() {
        _allergenNames = {for (final a in list) a.id: a.name};
      });
    } catch (_) {
      // best-effort: het detail-scherm toont dan de slugs zelf.
    }
  }

  /// `GET /recipes/products?search=&category=` (API.md §4), standaard
  /// **zonder** `scope`: globale (ge-seedde) producten + eigen huishoud-
  /// producten in één pagina (size 100 = server-max). Met het aparte
  /// "Persoonlijk"-filter-chip wél: `scope=household` filtert de globale
  /// catalogus server-side weg (de paginatie-tellers blijven correct).
  /// Plus de categorie-masterlist voor de dropdown (best-effort).
  /// `true` = gelukt.
  Future<bool> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final results = await Future.wait([
        _catalog.listProducts(
            size: 100,
            search: _search.text,
            categoryId: _categoryId,
            scope: _personal ? 'household' : null),
        _categories.isEmpty
            ? _catalog
                .listCategories()
                .catchError((_) => <ProductCategory>[])
            : Future.value(_categories),
      ]);
      if (!mounted) return false;
      setState(() {
        _items = (results[0] as ProductPage).content;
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

  /// Tikken op een kaart → het detail-scherm ([ProductDetailSheet]):
  /// foto, allergenen, verpakkingsvarianten, opslagregels — en voor
  /// eigen producten een "Bewerk product"-knop (de globale catalogus
  /// is alleen-lezen, API.md §4).
  Future<void> _openDetail(Product product) async {
    // De allergen-namen mogen nog niet geladen zijn (initState is async)
    // → wacht er op, anders toont het scherm de slugs zelf.
    if (_allergenNames.isEmpty) {
      await _loadAllergenNames();
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => ProductDetailSheet(
        product: product,
        categoryName: _catalog.categoryName(product.category),
        photoLoader: _files.fileBytes,
        allergenNames: _allergenNames,
        onEdit: product.global
            ? null
            : () async {
                if (!mounted) return;
                Navigator.of(context).pop();
                await _openForm(product: product);
              },
      ),
    );
  }

  /// Kaart-actie "In de voorraad zetten": de [AddItemSheet] opent met
  /// dit product al gekozen (Product-modus, naam/eenheid/voorkeurs-
  /// locatie toegepast). De locaties laden we hier (best-effort — de
  /// sheet kan altijd nog op de Inname); het toevoegen verandert de
  /// productlijst niet, dus [onSaved] doet niets.
  Future<void> _openInventorySheet(Product product) async {
    List<StorageLocation> locations = const [];
    try {
      locations = await _locationsSvc.locations();
    } catch (_) {
      // best-effort: de sheet kan altijd op "Inname".
    }
    if (!mounted) return;
    await AddItemSheet.show(
      context,
      inventory: _inventory,
      catalog: _catalog,
      recipes: _recipes,
      locations: locations,
      initialProduct: product,
      onSaved: () {},
    );
  }

  @override
  Widget build(BuildContext context) {
    final Widget content;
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
              title: 'Nog geen producten.',
              subtitle:
                  'Voeg producten toe die speciaal voor dit huishouden '
                  'relevant zijn — met bewaarregels en, optioneel, een foto.',
            );
    } else {
      content = ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        itemCount: _items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final product = _items[index];
          // Eigen product: bewerken/verwijderen; globale catalogus:
          // alleen-lezen (PATCH/DELETE op globale producten → 404, API.md §4).
          final isOwn = !product.global;
          return ProductCard(
            product: product,
            photoLoader: _files.fileBytes,
            categoryName: _catalog.categoryName(product.category),
            onTap: () => _openDetail(product),
            onAddToInventory: () => _openInventorySheet(product),
            onEdit: isOwn ? () => _openForm(product: product) : null,
            onDelete: isOwn ? () => _confirmDelete(product) : null,
          );
        },
      );
    }

    return Column(
      children: [
        // Filters (naam + categorie) — server-side (API.md §4): dezelfde
        // zoekvelden als [ProductPickerSheet].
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
        // Filter-rij: het aparte "Persoonlijk"-filter (chip; globale
        // catalogus weg) links, de categorie-dropdown (Alle + masterlist)
        // rechts.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
          child: Row(
            children: [
              FilterChip(
                avatar: const Icon(Icons.person_outline, size: 18),
                label: const Text('Persoonlijk'),
                selected: _personal,
                onSelected: (_) => _togglePersonal(),
              ),
              const SizedBox(width: 12),
              if (_categories.isNotEmpty)
                Expanded(
                  child: DropdownButtonFormField<String?>(
                    initialValue: _categoryId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'Categorie'),
                    items: [
                      const DropdownMenuItem<String?>(
                          value: null, child: Text('Alle')),
                      for (final c in _categories)
                        DropdownMenuItem<String?>(
                            value: c.id, child: Text(c.name)),
                    ],
                    onChanged: _onCategoryChanged,
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              content,
              // FAB: toevoegen is een huishoud-operatie — in de
              // gecombineerde lijst altijd zichtbaar (de catalogus is
              // globale, alleen-lezen seed-data). FAB als Stack-overleg:
              // de tab-content heeft géén eigen Scaffold (de balken zijn
              // van [HomeScaffold]).
              if (!_loading && _loadError == null)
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
