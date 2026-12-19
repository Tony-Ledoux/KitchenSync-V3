import 'dart:async';

import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/validators/validators.dart';
import 'package:frontend/core/widgets/app_date_field.dart';
import 'package:frontend/core/widgets/app_empty_state.dart';
import 'package:frontend/core/widgets/app_error_retry.dart';
import 'package:frontend/core/widgets/app_loading_view.dart';
import 'package:frontend/core/widgets/app_picker_row.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/inventory/services/inventory_service.dart';
import 'package:frontend/features/inventory/widgets/location_picker_sheet.dart';
import 'package:frontend/features/recipes/models/recipe.dart';
import 'package:frontend/features/recipes/services/recipe_service.dart';
import 'package:frontend/features/settings/models/product.dart';
import 'package:frontend/features/settings/models/storage_location.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';

/// "Voorraad toevoegen" als bottom sheet (API.md §6 `POST /stock/inventory`)
/// met drie modi (v0.1.29):
///
/// - **Product** — uit de catalogus: voorvult de hoeveelheid (basis-eenheid),
///   kiest bij voorkeur de locatie van `Product.storage.preferred` en
///   toont in de locatie-keuze de 3-niveau hints;
/// - **Eigen item** — vrije naam + eenheid (huishoud-privé, niet in de
///   catalogus);
/// - **Restje** — gekookte maaltijd (optioneel: koppelen aan een recept):
///   het verval wordt **standaard +3 dagen** voorgesteld (koelkast/Inname-
///   default van de server; kast/ander zijn +2d, vriezer +90d — een
///   expliciete datum wint altijd).
///
/// Alle modi: locatie = Inname of een huishoudlocatie ([LocationPickerSheet]);
/// bederfelijke items in de Inname krijgen de lichte **2-uur-hint**.
class AddItemSheet extends StatefulWidget {
  const AddItemSheet({
    super.key,
    required this.inventory,
    required this.catalog,
    required this.recipes,
    required this.locations,
    required this.onSaved,
    this.initialProduct,
    this.initialRecipe,
    this.mealId,
  });

  final InventoryService inventory;
  final ProductCatalogService catalog;
  final RecipeService recipes;

  /// Opslaglocaties van het actieve huishouden (voor de picker + labels).
  final List<StorageLocation> locations;

  /// Geroepen na een succesvolle opslag (de pagina ververs de lijst).
  final VoidCallback onSaved;

  /// Reeds gekozen product (bv. vanuit de Producten-pagina): de
  /// sheet opent in de **Product**-modus met dit product al toegepast
  /// (naam, eenheid-voorstel, voorkeurslocatie). `null` = leeg start.
  final Product? initialProduct;

  /// Restjes-herkomst (v0.1.38, bv. vanuit de Planning): de sheet opent
  /// direct in de **Restje**-modus met [initialRecipe] al gekoppeld (de
  /// naam wordt voorgesteld als `"{receptnaam} (restje)"`). `null` = leeg.
  final Recipe? initialRecipe;

  /// De geplande maaltijd waar [initialRecipe] uit komt (Planning `Meal.id`):
  /// wordt bij opslag meegegeven als `source.mealId` — het restje is dan
  /// herleidbaar naar de maaltijd (API.md §6, `PREPARED_MEAL`).
  final String? mealId;

  /// Toont de sheet; sluit na een succesvolle opslag.
  static Future<void> show(
    BuildContext context, {
    required InventoryService inventory,
    required ProductCatalogService catalog,
    required RecipeService recipes,
    required List<StorageLocation> locations,
    required VoidCallback onSaved,
    Product? initialProduct,
    Recipe? initialRecipe,
    String? mealId,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => AddItemSheet(
        inventory: inventory,
        catalog: catalog,
        recipes: recipes,
        locations: locations,
        onSaved: onSaved,
        initialProduct: initialProduct,
        initialRecipe: initialRecipe,
        mealId: mealId,
      ),
    );
  }

  @override
  State<AddItemSheet> createState() => _AddItemSheetState();
}

class _AddItemSheetState extends State<AddItemSheet> {
  final _formKey = GlobalKey<FormState>();

  // ── Modus ─────────────────────────────────────────────────────────────
  int _mode = 0; // 0 = product, 1 = eigen item, 2 = restje

  // ── Product-modus ─────────────────────────────────────────────────────
  Product? _product;

  /// Geselecteerde productnaam als **veldwaarde** (niet als hint):
  /// zo is direct zichtbaar of er al een product gekozen is.
  final TextEditingController _productValue = TextEditingController();

  // ── Velden (eigen item / restje) ──────────────────────────────────────
  final TextEditingController _name = TextEditingController();
  final TextEditingController _unit = TextEditingController();
  final TextEditingController _quantity = TextEditingController();
  final TextEditingController _expiry = TextEditingController();

  /// Gekozen locatie; `null` = Inname (staging).
  String? _locationId;

  /// Optionele receptlink (restje-modus).
  Recipe? _recipe;

  bool _saving = false;
  bool _expiryTouched = false;

  /// Restje-modus: het voorgestelde verval (+3 dagen) — toont als
  /// helper en wordt de initiele waarde van het veld.
  DateTime get _leftoverDefault => DateTime.now().add(const Duration(days: 3));

  @override
  void initState() {
    super.initState();
    final product = widget.initialProduct;
    if (product != null) {
      _applyProduct(product);
    } else {
      // Restjes-herkomst (v0.1.38): direct in de Restje-modus, met de
      // receptlink al gezet, de naam voorgesteld en het +3-dagen-
      // vervalvoorstel (zelfde default als bij een modus-wissel).
      final recipe = widget.initialRecipe;
      if (recipe != null) {
        _mode = 2;
        _recipe = recipe;
        if (_name.text.trim().isEmpty) {
          _name.text = '${recipe.name} (restje)';
        }
        if (!_expiryTouched && _expiry.text.trim().isEmpty) {
          _expiry.text = _displayDate(_leftoverDefault);
        }
      }
    }
  }

  // ── Modus-wissel ──────────────────────────────────────────────────────

  void _switchMode(int mode) {
    setState(() {
      _mode = mode;
      if (mode == 2) {
        // Restje: voorstel +3 dagen (server-default koelkast/Inname).
        if (!_expiryTouched && _expiry.text.trim().isEmpty) {
          _expiry.text = _displayDate(_leftoverDefault);
        }
      }
    });
  }

  /// Product toepassen (selectie uit de picker óf [initialProduct]):
  /// de naam als veldwaarde, een aantal-voorstel (`1`) + de basis-eenheid
  /// van het product (als die velden nog leeg zijn) én de
  /// voorkeurslocatie (als er nog niet gekozen is en er een is van dat
  /// type).
  void _applyProduct(Product product) {
    _product = product;
    _productValue.text = product.name;
    if (_quantity.text.trim().isEmpty) {
      _quantity.text = '1';
    }
    if (_unit.text.trim().isEmpty) {
      final unit = product.unit.trim();
      if (unit.isNotEmpty) _unit.text = unit;
    }
    if (_locationId == null && product.storage != null) {
      final preferred = product.storage!.preferred;
      for (final loc in widget.locations) {
        if (loc.type == preferred) {
          _locationId = loc.id;
          break;
        }
      }
    }
  }

  /// Product deselecteren (de "X" in het veld): de naam verdwijnt, de
  /// eventueel al ingevulde hoeveelheid blijft (vrije tekst).
  void _clearProduct() {
    _product = null;
    _productValue.text = '';
  }

  // ── Opslaan ───────────────────────────────────────────────────────────

  Future<void> _save() async {
    // Lokale voorvalidatie (spiegel van de server-regels §6, 400):
    // getal (> 0) + eenheid, product/naam per modus, datumvorm.
    if (!_formKey.currentState!.validate()) return;
    if (_saving) return;
    setState(() => _saving = true);

    // De validators hebben alles gecontroleerd — hier alleen nog parsen.
    final quantity = double.tryParse(_quantity.text.trim().replaceAll(',', '.'))!;
    final unit = _unit.text.trim();
    final expires = _parseDate(_expiry.text);
    final name = _name.text.trim();
    try {
      switch (_mode) {
        case 0:
          await widget.inventory.create(
            locationId: _locationId,
            productId: _product!.id,
            quantity: quantity,
            unit: unit,
            expiresAt: expires,
          );
          break;
        case 1:
          await widget.inventory.create(
            locationId: _locationId,
            customName: name,
            quantity: quantity,
            unit: unit,
            expiresAt: expires,
          );
          break;
        default:
          await widget.inventory.create(
            locationId: _locationId,
            customName: name,
            quantity: quantity,
            unit: unit,
            expiresAt: expires,
            sourceType: 'PREPARED_MEAL',
            mealId: widget.mealId,
            recipeId: _recipe?.id,
          );
          break;
      }
      if (!mounted) return;
      AppSnackbar.showSuccess(context, 'Toegevoegd aan de voorraad.');
      widget.onSaved();
      Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(context, 'Toevoegen mislukte. Probeer het opnieuw.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _productValue.dispose();
    _name.dispose();
    _unit.dispose();
    _quantity.dispose();
    _expiry.dispose();
    super.dispose();
  }

  // ── UI ────────────────────────────────────────────────────────────────

  String _locationLabel() {
    if (_locationId == null) return 'Inname (nog niet weggelaten)';
    for (final loc in widget.locations) {
      if (loc.id == _locationId) return loc.name;
    }
    return 'Onbekend';
  }

  String _displayDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/${d.year}';

  DateTime? _parseDate(String text) {
    final parts = text.trim().split('/');
    if (parts.length != 3) return null;
    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day == null || month == null || year == null) return null;
    return DateTime(year, month, day);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Text(
                  'Voorraad toevoegen',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ),
            Flexible(
              fit: FlexFit.loose,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Form(
                  key: _formKey,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                    // ── Modus ────────────────────────────────────────────
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 0, label: Text('Product')),
                        ButtonSegment(value: 1, label: Text('Eigen item')),
                        ButtonSegment(value: 2, label: Text('Restje')),
                      ],
                      selected: {_mode},
                      onSelectionChanged: (s) => _switchMode(s.first),
                    ),
                    const SizedBox(height: 12),

                    // ── Product-modus ────────────────────────────────────
                    if (_mode == 0) ...[
                      // De gekozen naam is de **waarde** van het veld
                      // (niet de hint) + een "X" om het te wissen — zo
                      // is direct zichtbaar of er al een product staat.
                      AppTextField(
                        controller: _productValue,
                        label: 'Product',
                        icon: Icons.category_outlined,
                        hint: 'Kies een product…',
                        readOnly: true,
                        validator: (_) =>
                            _product == null ? 'Kies eerst een product.' : null,
                        suffixIcon: _product == null ? null : Icons.close,
                        onSuffixIconTap: _product == null
                            ? null
                            : () => setState(_clearProduct),
                        onTap: () async {
                          final p = await _ProductSearchSheet.show(
                            context,
                            catalog: widget.catalog,
                          );
                          if (p == null) return;
                          setState(() => _applyProduct(p));
                        },
                      ),
                    ],

                    // ── Naam (eigen item / restje) ─────────────────────
                    if (_mode != 0) ...[
                      AppTextField(
                        controller: _name,
                        label: 'Naam',
                        icon: Icons.title,
                        hint: _mode == 2
                            ? 'Bijv. Gekookte kip (restje)'
                            : 'Bijv. Zelfgemaakte chutney',
                        validator: Validators.required(
                            message: 'Vul eerst de naam in.'),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // ── Receptlink (restje, optioneel) ─────────────────
                    if (_mode == 2)
                      _RecipeLinkRow(
                        recipe: _recipe,
                        recipes: widget.recipes,
                        onChanged: (r) => setState(() => _recipe = r),
                      ),

                    // ── Aantal + eenheid (alle modi, v0.1.32) ──────────
                    // Structuurde hoeveelheid: getal + statische eenheid
                    // per item (de server rekent mee bij consume/split).
                    // In de product-modus is de eenheid al voorgevuld met
                    // de basis-eenheid van het product (bewerkbaar).
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 2,
                          child: AppTextField(
                            controller: _quantity,
                            label: 'Aantal',
                            icon: Icons.numbers,
                            hint: 'Bijv. 1, 250, 0,5',
                            keyboardType:
                                const TextInputType.numberWithOptions(
                                    decimal: true),
                            validator: Validators.positiveNumber(
                              emptyMessage:
                                  'Vul een geldig aantal in (groter dan 0).',
                              invalidMessage:
                                  'Vul een geldig aantal in (groter dan 0).',
                              notPositiveMessage:
                                  'Vul een geldig aantal in (groter dan 0).',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 3,
                          child: AppTextField(
                            controller: _unit,
                            label: 'Eenheid',
                            icon: Icons.tag,
                            hint: 'Bijv. gram, stuk, liter',
                            validator: Validators.required(
                                message:
                                    'Vul een eenheid in (bv. gram, stuk, liter).'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // ── Locatie (alle modi) ─────────────────────────────
                    AppTextField(
                      label: 'Opslaglocatie',
                      icon: Icons.home_outlined,
                      readOnly: true,
                      onTap: () async {
                        final picked = await LocationPickerSheet.show(
                          context,
                          locations: widget.locations,
                          product: _mode == 0 ? _product : null,
                          currentLocationId: _locationId,
                        );
                        if (picked == null) return; // geannuleerd
                        // `LocationPickerSheet.inname` ('') = Inname kiezen.
                        setState(
                            () => _locationId =
                                picked.isEmpty ? null : picked);
                      },
                      hint: 'Kies de locatie',
                      helper: _locationLabel(),
                    ),

                    // 2-uur-hint (v0.1.29): bederfelijke items in de
                    // Inname — lichte waarschuwing, géén blokkering.
                    if (_locationId == null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.hourglass_bottom,
                              size: 18,
                              color: theme.colorScheme.onSecondaryContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Bederft het product? Zet het binnen 2 uur '
                                'in de koelkast of de vriezer.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSecondaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),

                    // ── Verval (alle modi) ──────────────────────────────
                    AppDateField(
                      controller: _expiry,
                      label: 'Vervaldatum (optioneel)',
                      icon: Icons.cake_outlined,
                      hint: _mode == 2
                          ? _displayDate(_leftoverDefault)
                          : 'dd/mm/jjjj',
                      helper: _mode == 2
                          ? 'Standaard voor restjes: +3 dagen '
                              '(koelkast/Inname); kast/ander +2, vriezer +90 — '
                              'een expliciete datum wint altijd.'
                          : null,
                      onChanged: (_) => setState(() => _expiryTouched = true),
                      lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
                      validator: Validators.dmyDate(),
                    ),
                    ],
                  ),
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: _saving ? null : () => Navigator.of(context).pop(),
                      child: const Text('Annuleren'),
                    ),
                    FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.add_shopping_cart, size: 18),
                      label: const Text('Toevoegen'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Receptlink (restje-modus): een read-only rij die een zoek-sheet opent;
/// "Geen recept" verwijdert de link.
class _RecipeLinkRow extends StatelessWidget {
  const _RecipeLinkRow({
    required this.recipe,
    required this.recipes,
    required this.onChanged,
  });

  final Recipe? recipe;
  final RecipeService recipes;
  final ValueChanged<Recipe?> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppTextField(
          label: 'Recept (optioneel)',
          icon: Icons.restaurant_menu,
          readOnly: true,
          onTap: () async {
            final r = await _RecipeSearchSheet.show(context, recipes: recipes);
            if (r != null) onChanged(r);
          },
          hint: 'Kies het recept (optioneel)',
          helper: recipe == null ? 'Geen recept gekoppeld.' : 'Koppelen? Tik hier.',
        ),
        if (recipe != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Icon(Icons.link, size: 16, color: theme.colorScheme.outline),
                const SizedBox(width: 6),
                Expanded(child: Text(recipe!.name, style: theme.textTheme.bodyMedium)),
                TextButton(
                  onPressed: () => onChanged(null),
                  child: const Text('Ontkoppelen'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Product-zoeksheet: server-side naam-zoek (`GET /recipes/products?search=`)
/// met enkele-selectie. Retourneert het gekozen [Product] of `null`.
class _ProductSearchSheet extends StatefulWidget {
  const _ProductSearchSheet({required this.catalog});

  final ProductCatalogService catalog;

  static Future<Product?> show(
    BuildContext context, {
    required ProductCatalogService catalog,
  }) {
    return showModalBottomSheet<Product>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ProductSearchSheet(catalog: catalog),
    );
  }

  @override
  State<_ProductSearchSheet> createState() => _ProductSearchSheetState();
}

class _ProductSearchSheetState extends State<_ProductSearchSheet> {
  static const Duration _debounce = Duration(milliseconds: 350);

  final TextEditingController _search = TextEditingController();
  Timer? _timer;
  ProductPage? _page;
  bool _loading = true;
  Object? _error;

  /// Categorie-id → toonbare naam (masterlist) — zodat de rij-subtitle
  /// "Zuivel · liter" toont i.p.v. de ruwe masterlist-id (een UUID).
  Map<String, String> _categoryNames = const {};

  @override
  void initState() {
    super.initState();
    _load(null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _load(String? query) {
    setState(() {
      _loading = true;
      _error = null;
    });
    Future.wait([
      widget.catalog.listProducts(page: 0, size: 100, search: query),
      widget.catalog
          .listCategories()
          .catchError((Object _) => const <ProductCategory>[]),
    ])
        .then((results) {
          if (!mounted) return;
          setState(() {
            _page = results[0] as ProductPage;
            _categoryNames = {
              for (final c in results[1] as List<ProductCategory>) c.id: c.name,
            };
            _loading = false;
          });
        })
        .catchError((Object e) {
          if (!mounted) return;
          setState(() {
            _error = e;
            _loading = false;
          });
        });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final results = _page?.content ?? const <Product>[];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Kies een product',
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              AppTextField(
                controller: _search,
                label: 'Zoeken',
                icon: Icons.search,
                hint: 'Bijv. melk of kaas',
                onChanged: (_) {
                  _timer?.cancel();
                  _timer = Timer(_debounce, () {
                    final q = _search.text.trim();
                    _load(q.isEmpty ? null : q);
                  });
                },
              ),
              const SizedBox(height: 12),
              Flexible(
                fit: FlexFit.loose,
                child: _buildList(results),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildList(List<Product> results) {
    if (_loading && _page == null) return const AppLoadingView();
    if (_error != null) {
      return AppErrorRetry(
        message: _error is ApiException ? (_error! as ApiException).message
            : 'De productlijst kon niet geladen worden.',
        onRetry: () => _load(_search.text.trim()),
      );
    }
    if (results.isEmpty) {
      return AppEmptyState(
        icon: Icons.search_off,
        title: 'Geen producten gevonden.',
        subtitle: 'Probeer een andere naam, of gebruik "Eigen item".',
      );
    }
    return SizedBox(
      height: 320,
      child: ListView(
        children: [
          for (final p in results)
            AppPickerRow(
              title: p.name,
              subtitle: _rowSubtitle(p),
              selected: false,
              onTap: () => Navigator.of(context).pop(p),
            ),
        ],
      ),
    );
  }

  /// Rij-subtitle: de **categorienaam** (masterlist, i.p.v. de ruwe id —
  /// een UUID) en de basis-eenheid, bv. "Zuivel · liter".
  String? _rowSubtitle(Product p) {
    final category = p.category.isEmpty ? null : _categoryNames[p.category];
    final parts = <String>[
      ?category,
      if (p.unit.isNotEmpty) p.unit,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

/// Recept-zoeksheet: huishoud-recepten (`GET /recipes?search=`) met
/// enkele-selectie. Retourneert het gekozen [Recipe] of `null`.
class _RecipeSearchSheet extends StatefulWidget {
  const _RecipeSearchSheet({required this.recipes});

  final RecipeService recipes;

  static Future<Recipe?> show(
    BuildContext context, {
    required RecipeService recipes,
  }) {
    return showModalBottomSheet<Recipe>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _RecipeSearchSheet(recipes: recipes),
    );
  }

  @override
  State<_RecipeSearchSheet> createState() => _RecipeSearchSheetState();
}

class _RecipeSearchSheetState extends State<_RecipeSearchSheet> {
  static const Duration _debounce = Duration(milliseconds: 350);

  final TextEditingController _search = TextEditingController();
  Timer? _timer;
  List<Recipe> _recipes = const [];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load(null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _load(String? query) {
    setState(() {
      _loading = true;
      _error = null;
    });
    widget.recipes
        .listHousehold(search: query)
        .then((list) {
          if (!mounted) return;
          setState(() {
            _recipes = list;
            _loading = false;
          });
        })
        .catchError((Object e) {
          if (!mounted) return;
          setState(() {
            _error = e;
            _loading = false;
          });
        });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.6,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Koppel een recept (optioneel)',
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              AppTextField(
                controller: _search,
                label: 'Zoeken',
                icon: Icons.search,
                hint: 'Bijv. kip, biefstuk',
                onChanged: (_) {
                  _timer?.cancel();
                  _timer = Timer(_debounce, () {
                    final q = _search.text.trim();
                    _load(q.isEmpty ? null : q);
                  });
                },
              ),
              const SizedBox(height: 12),
              Flexible(
                fit: FlexFit.loose,
                child: _buildList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildList() {
    if (_loading && _recipes.isEmpty) return const AppLoadingView();
    if (_error != null) {
      return AppErrorRetry(
        message: _error is ApiException ? (_error! as ApiException).message
            : 'De receptenlijst kon niet geladen worden.',
        onRetry: () => _load(_search.text.trim()),
      );
    }
    if (_recipes.isEmpty) {
      return AppEmptyState(
        icon: Icons.restaurant_menu,
        title: 'Geen (huishoud-)recepten gevonden.',
        subtitle: 'Je kunt het restje ook zonder recept toevoegen.',
      );
    }
    return SizedBox(
      height: 280,
      child: ListView(
        children: [
          for (final r in _recipes)
            AppPickerRow(
              title: r.name,
              selected: false,
              onTap: () => Navigator.of(context).pop(r),
            ),
        ],
      ),
    );
  }
}
