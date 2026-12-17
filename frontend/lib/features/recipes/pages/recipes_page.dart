import 'dart:async';

import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_confirm_dialog.dart';
import 'package:frontend/core/widgets/app_empty_state.dart';
import 'package:frontend/core/widgets/app_error_retry.dart';
import 'package:frontend/core/widgets/app_loading_view.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/ai/services/ai_service.dart';
import 'package:frontend/features/ai/widgets/ai_recipe_sheet.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/files/services/file_service.dart';
import 'package:frontend/features/products/services/household_product_service.dart';
import 'package:frontend/features/recipes/models/recipe.dart';
import 'package:frontend/features/recipes/services/recipe_service.dart';
import 'package:frontend/features/recipes/widgets/recipe_card.dart';
import 'package:frontend/features/recipes/widgets/recipe_detail_sheet.dart';
import 'package:frontend/features/recipes/widgets/recipe_form_sheet.dart';
import 'package:frontend/features/recipes/widgets/recipe_rating_section.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';
import 'package:frontend/features/settings/widgets/avatar_picker_sheet.dart';

/// Recepten-tab (API.md §4): **één gecombineerde lijst** met de eigen
/// huishoud-recepten (met foto-galerij) én de **globale
/// receptencatalogus** (alleen-lezen — sinds v0.1.31 is het forken van
/// catalogus-recepten verwijderd; globale recepten zijn niet kopieerbaar).
///
/// - **Lijst**: eigen recepten eerst, daarna de globale; per recept een
///   [RecipeCard] met foto-tile, naam, meta-regel en de acties.
/// - **Tik op een kaart** = het detail-scherm ([RecipeDetailSheet]):
///   hoofd-foto, beschrijving, allergenen (unie over de ingrediënten),
///   ingrediënten (namen) en stappen.
/// - **Eigen recepten** (`global == false`): "Bewerk" ([RecipeFormSheet])
///   en "Verwijderen" (bevestiging; hard-delete — de foto's blijven tot
///   GC in de storage, API.md §4).
/// - **Globale recepten** (`global == true`): alleen-lezen (géén fork-
///   actie sinds v0.1.31); PATCH/DELETE op globale recepten → `404`
///   (anti-lek, API.md §4).
/// - **FABs**: "Recept toevoegen" (altijd) + "AI-recept" (alleen als
///   `GET /ai/settings` → `configured: true`, API.md §8).
///
/// Tab-content van [HomeScaffold] (geen eigen `Scaffold`): de FABs zijn
/// [Stack]-overleg, want de balken (AppBar/`NavigationBar`) zijn van het
/// frame. De tenant-context (`householdId`) komt uitsluitend uit de
/// gateway-headers (AGENTS.md) — de body's bevatten die nooit.
class RecipesPage extends StatefulWidget {
  const RecipesPage({super.key, required this.auth, this.pickPhoto});

  final AuthService auth;

  /// Galerij/camera → bytes; `null` = de product-implementatie
  /// ([recipeFormPickPhoto]). Tests injecteren een fake — de
  /// `ImagePicker` is een platform-plugin zonder unit-test-kanaal
  /// (zelfde patroon als de producten-feature).
  final Future<List<int>?> Function(AvatarSource)? pickPhoto;

  @override
  State<RecipesPage> createState() => _RecipesPageState();
}

class _RecipesPageState extends State<RecipesPage> {
  late final RecipeService _recipes = RecipeService(widget.auth.api);
  late final ProductCatalogService _catalog =
      ProductCatalogService(widget.auth.api);
  late final AllergenMasterService _allergenService =
      AllergenMasterService(widget.auth.api);
  late final FileService _files = FileService(widget.auth.api);
  late final AiService _ai = AiService(widget.auth.api);
  late final HouseholdProductService _products =
      HouseholdProductService(widget.auth.api);

  /// `true` als dit huishouden een AI-instelling heeft (`GET /ai/settings`,
  /// best-effort) — alleen dan is de "AI-recept"-FAB zichtbaar (API.md §8).
  bool _aiAvailable = false;

  // ── Filters (naam + categorie, server-side — API.md §4) ─────────────
  /// Server-side naam-zoekveld; de invoer wordt gedebounced (350 ms)
  /// vóórdat de lijst wordt herladen.
  final TextEditingController _search = TextEditingController();

  Timer? _searchTimer;

  /// Geselecteerde recept-categorie-slug in de dropdown (API.md §4);
  /// `null` = "Alle".
  String? _category;

  /// Apart filter-item "Persoonlijk": alleen de eigen huishoud-recepten —
  /// de globale receptencatalogus wordt níét opgehaald (en dus niet
  /// getoond).
  bool _personal = false;

  /// `true` als er een naam-, categorie- of scope-filter actief is —
  /// voor de leeg-state-boodschap ("geen resultaten" i.p.v.
  /// "nog geen recepten").
  bool get _filtering =>
      _search.text.trim().isNotEmpty || _category != null || _personal;

  static const Duration _searchDebounce = Duration(milliseconds: 350);

  // ── Gecombineerde lijst-state ────────────────────────────────────────
  /// Eén lijst: eigen recepten eerst, daarna de globale catalogus
  /// (`global == false` = eigen, `global == true` = catalogus).
  List<Recipe> _items = const [];
  bool _loading = true;
  Object? _loadError;

  /// Ingrediënt-`productId` → naam (best-effort, voor de kaart-labels).
  Map<String, String> _names = const {};
  /// Ingrediënt-`productId` → allergenen-slugs (best-effort; bron voor
  /// de allergenen-sectie in het detail-scherm).
  Map<String, List<String>> _productAllergens = const {};
  /// Allergen-slug → naam (masterlist; best-effort — bij een mislukte
  /// ophaling toont het detail-scherm de slug zelf).
  Map<String, String> _allergenNames = const {};

  @override
  void initState() {
    super.initState();
    _load();
    _loadAllergenNames();
    _loadAiAvailability();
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

  /// Dropdown-selectie (categorie-slug of "Alle") — `null` = "Alle"
  /// (geen filter).
  void _onCategoryChanged(String? value) {
    setState(() => _category = value);
    _load();
  }

  /// "Persoonlijk"-chip (apart filter-item, níét in de dropdown):
  /// togt de weergave op eigen recepten (catalogus uit de lijst).
  void _togglePersonal() {
    setState(() => _personal = !_personal);
    _load();
  }

  /// `GET /ai/settings` (best-effort): bepaalt of de "AI-recept"-FAB
  /// zichtbaar is. Een mislukte call mag de pagina niet breken — de FAB
  /// is dan gewoon afwezig (de AI-instellingenpagina is de bron van
  /// waarheid voor de instelling zelf).
  Future<void> _loadAiAvailability() async {
    try {
      final settings = await _ai.getSettings();
      if (!mounted) return;
      setState(() => _aiAvailable = settings.configured);
    } catch (_) {
      // best-effort: FAB blijft verborgen.
    }
  }

  /// De AI-voorstel-flow (API.md §8, v0.1.26): sheet met formulier +
  /// voorstel-weergave; na expliciete goedkeuring toont de sheet het
  /// recept en pop't `true` — daarna verversen + bevestigen.
  ///
  /// [isDismissible: false]: een buiten-klik sluit de sheet níét —
  /// tijdens de LLM-call (tot ~2 min) zou de lopende request anders
  /// verwezen worden; elke fase heeft een expliciete sluitknop
  /// (Annuleren / Annuleer / Verwerp).
  Future<void> _openAiRecipe() async {
    final approved = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      isDismissible: false,
      builder: (_) => AiRecipeSheet(
        ai: _ai,
        recipes: _recipes,
        products: _products,
      ),
    );
    if (approved != true || !mounted) return;
    if (await _load() && mounted) {
      AppSnackbar.showSuccess(
          context, 'AI-recept toegevoegd aan je eigen recepten.');
    }
  }

  /// Allergen-masterlist (slug → naam, API.md §4) — best-effort: een
  /// mislukte ophaling mag de pagina niet breken (het detail-scherm toont
  /// dan de slug zelf).
  Future<void> _loadAllergenNames() async {
    try {
      final list = await _allergenService.listAllergens();
      if (!mounted) return;
      setState(() {
        _allergenNames = {for (final a in list) a.id: a.name};
      });
    } catch (_) {
      // best-effort: het detail-scherm toont dan de slugs zelf.
    }
  }

  /// De gecombineerde lijst: `GET /recipes` (eigen) én
  /// `GET /recipes/catalog` (globale catalogus) in één pass, met de
  /// actieve filters (server-side, API.md §4). Met het aparte
  /// "Persoonlijk"-filter-chip wordt de catalogus-call overgeslagen
  /// (eigen recepten alleen). Plus best-effort ingredientennaam- en
  /// allergen-lookups voor de kaart-labels en het detail-scherm.
  /// `true` = gelukt.
  Future<bool> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final search = _search.text;
      final category = _category;
      final results = await Future.wait([
        _recipes.listHousehold(search: search, category: category),
        _personal
            ? Future.value(const <Recipe>[])
            : _recipes.catalog(search: search, category: category),
      ]);
      final items = <Recipe>[
        ...results[0],
        ...results[1],
      ];

      Map<String, String> names = const {};
      Map<String, List<String>> allergens = const {};
      final ids = {
        for (final r in items)
          for (final i in r.ingredients)
            if (i.productId != null) i.productId!,
      };
      if (ids.isNotEmpty) {
        try {
          names = await _catalog.namesFor(ids);
        } catch (_) {
          // best-effort: de chip toont dan de id zelf.
        }
        try {
          allergens = await _catalog.allergensFor(ids);
        } catch (_) {
          // best-effort: het detail toont dan géén allergenen-sectie.
        }
      }
      if (!mounted) return false;
      setState(() {
        _items = items;
        _names = names;
        _productAllergens = allergens;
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
    return 'De recepten konden niet geladen worden.';
  }

  // ── Acties ───────────────────────────────────────────────────────────

  /// Form-sheet (nieuw recept of wijzigen); de sheet pop't `true` na
  /// succes — daarna verversen en bevestigen.
  Future<void> _openForm({Recipe? recipe}) async {
    final created = recipe == null;
    if (!mounted) return;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => RecipeFormSheet(
        service: _recipes,
        catalog: _catalog,
        files: _files,
        pickPhoto: widget.pickPhoto ?? recipeFormPickPhoto,
        recipe: recipe,
      ),
    );
    if (ok != true || !mounted) return;
    if (await _load() && mounted) {
      AppSnackbar.showSuccess(
          context, created ? 'Recept toegevoegd.' : 'Recept bijgewerkt.');
    }
  }

  /// Bevestigingsdialoog vóór `DELETE /recipes/{id}` (hard-delete,
  /// API.md §4: géén soft-delete-flag voor recepten; de foto's blijven
  /// in de file-storage staan tot GC).
  Future<void> _confirmDelete(Recipe recipe) async {
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Recept verwijderen?',
      message:
          '"${recipe.name}" wordt definitief uit dit huishouden '
          'verwijderd.',
      confirmLabel: 'Verwijderen',
      danger: true,
    );
    if (!confirmed) return;

    try {
      await _recipes.remove(recipe.id);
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
    if (!mounted) return;
    if (await _load() && mounted) {
      AppSnackbar.showSuccess(context, '"${recipe.name}" verwijderd.');
    }
  }

  /// Tikken op een kaart → het **read-only** detail-scherm
  /// ([RecipeDetailSheet]): hoofd-foto, beschrijving, allergenen (unie
  /// over de ingrediënten), ingrediënten (namen) en stappen.
  /// "Bewerk" (eigen recept) sluit eerst het scherm en voert de actie
  /// uit (zelfde callback als de kaart-knop). Globale recepten zijn
/// alleen-lezen — daar is géén actie (sinds v0.1.31 géén fork meer).
  Future<void> _openDetail(Recipe recipe) async {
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
      builder: (_) => RecipeDetailSheet(
        recipe: recipe,
        photoLoader: _files.fileBytes,
        productNames: _names,
        allergens: _allergensFor(recipe),
        allergenNames: _allergenNames,
        onEdit: recipe.global
            ? null
            : () async {
                if (!mounted) return;
                Navigator.of(context).pop();
                await _openForm(recipe: recipe);
              },
        // Beoordelingen (API.md §4, v0.1.31) — eigen én catalogus-recepten;
        // de sectie is zelf best-effort (een mislukte call breekt het
        // detail-scherm níét).
        ratingSection: RecipeRatingSection(
          recipeId: recipe.id,
          service: _recipes,
          auth: widget.auth,
        ),
      ),
    );
  }

  /// Allergenen (slugs) in [recipe]: de unie over alle ingrediënten uit
  /// de productcatalogus ([_productAllergens]), in de volgorde waarin de
  /// ingrediënten optreden, uniek. Ingrediënten zonder (opgelosbaar)
  /// catalogus-product leveren géén allergenen op.
  List<String> _allergensFor(Recipe recipe) {
    final seen = <String>{};
    final result = <String>[];
    for (final i in recipe.ingredients) {
      final id = i.productId;
      if (id == null) continue;
      for (final slug in _productAllergens[id] ?? const <String>[]) {
        if (seen.add(slug)) result.add(slug);
      }
    }
    return result;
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
              title: 'Geen recepten gevonden.',
              subtitle: 'Pas de zoekterm of de categorie aan.',
            )
          : const AppEmptyState(
              icon: Icons.restaurant_menu,
              title: 'Nog geen recepten.',
              subtitle: 'Voeg je eerste eigen recept toe.',
            );
    } else {
      content = ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        itemCount: _items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final recipe = _items[index];
          // Eigen recept: bewerken/verwijderen; globale catalogus:
          // alleen-lezen (PATCH/DELETE op globale recepten → 404,
          // API.md §4; sinds v0.1.31 géén fork-actie meer).
          final isOwn = !recipe.global;
          return RecipeCard(
            recipe: recipe,
            photoLoader: _files.fileBytes,
            productNames: _names,
            onTap: () => _openDetail(recipe),
            onEdit: isOwn ? () => _openForm(recipe: recipe) : null,
            onDelete: isOwn ? () => _confirmDelete(recipe) : null,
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
            hint: 'Bijv. kipstoofpot of shake',
            onChanged: _searchChanged,
          ),
        ),
        // Filter-rij: het aparte "Persoonlijk"-filter (chip; globale
        // catalogus uit de lijst) links, de categorie-dropdown
        // (Alle + de 8 recept-categorieën) rechts.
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
              Expanded(
                child: DropdownButtonFormField<String?>(
                  initialValue: _category,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Categorie'),
                  items: [
                    const DropdownMenuItem<String?>(
                        value: null, child: Text('Alle')),
                    for (final entry in recipeCategoryLabels.entries)
                      DropdownMenuItem<String?>(
                          value: entry.key, child: Text(entry.value)),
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
              // FABs: toevoegen (één eigen recept) is een huishoud-
              // operatie — in de gecombineerde lijst altijd zichtbaar.
              if (!_loading && _loadError == null) ...[
                if (_aiAvailable)
                  Positioned(
                    right: 16,
                    bottom: 88,
                    child: FloatingActionButton.extended(
                      onPressed: _openAiRecipe,
                      icon: const Icon(Icons.auto_awesome),
                      label: const Text('AI-recept'),
                    ),
                  ),
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: FloatingActionButton.extended(
                    onPressed: () => _openForm(),
                    icon: const Icon(Icons.add),
                    label: const Text('Recept toevoegen'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
