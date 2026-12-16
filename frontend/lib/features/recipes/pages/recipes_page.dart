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
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';
import 'package:frontend/features/settings/widgets/avatar_picker_sheet.dart';

/// Recepten-tab (API.md §4): **persoonlijke recepten** van het actieve
/// huishouden met een foto-galerij, plus de **globale receptencatalogus**
/// (alleen-lezen — een recept forken = `POST /recipes/{id}/fork` maakt
/// een eigen, onafhankelijk bewerkbare kopie).
///
/// - **Mijn recepten**: lijst + "Recept toevoegen"-FAB; tikken =
///   detail-scherm ([RecipeDetailSheet], met de uit de ingrediënten
///   afgeleide allergenen), "Bewerk" = [RecipeFormSheet], verwijderen
///   met bevestiging (hard-delete, API.md §4 — de foto's blijven tot GC
///   in de storage).
/// - **Catalogus**: globale recepten; tikken = detail-scherm, per kaart
///   "Kopieer" (fork) → de kopie verschijnt in "Mijn recepten".
///
/// Tab-content van [HomeScaffold] (geen eigen `Scaffold`): de FAB is een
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
  /// De twee segmenten: eigen recepten (schrijfbaar) vs. de globale
  /// catalogus (alleen-lezen + forken).
  String _segment = 'mine';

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
  /// vóórdat het actieve segment wordt herladen.
  final TextEditingController _search = TextEditingController();

  Timer? _searchTimer;

  /// Geselecteerde recept-categorie-slug (API.md §4, v0.1.26);
  /// `null` = "Alle".
  String? _category;

  /// `true` als er een naam- of categorie-filter actief is — voor de
  /// leeg-state-boodschap ("geen resultaten" i.p.v. "nog geen recepten").
  bool get _filtering => _search.text.trim().isNotEmpty || _category != null;

  static const Duration _searchDebounce = Duration(milliseconds: 350);

  /// Gedebounced herladen van het **actieve** segment (zelfde patroon
  /// als [ProductPickerSheet]).
  void _searchChanged(String _) {
    _searchTimer?.cancel();
    _searchTimer = Timer(_searchDebounce, _reloadActive);
  }

  /// Categorie-chip: opnieuw-tikken op de actieve chip (of op "Alle")
  /// schakelt het filter uit.
  void _toggleCategory(String slug) {
    setState(() {
      _category = _category == slug ? null : slug;
    });
    _reloadActive();
  }

  /// Het actieve segment opnieuw laden (met de actieve filters).
  void _reloadActive() {
    if (_segment == 'mine') {
      _loadMine();
    } else {
      _loadCatalog();
    }
  }

  // ── "Mijn recepten"-state ────────────────────────────────────────────
  List<Recipe> _mine = const [];
  bool _mineLoading = true;
  Object? _mineError;
  /// Ingrediënt-`productId` → naam (best-effort, voor de kaart-labels).
  Map<String, String> _names = const {};
  /// Ingrediënt-`productId` → allergenen-slugs (best-effort; bron voor
  /// de allergenen-sectie in het detail-scherm).
  Map<String, List<String>> _productAllergens = const {};
  /// Allergen-slug → naam (masterlist; best-effort — bij een mislukte
  /// ophaling toont het detail-scherm de slug zelf).
  Map<String, String> _allergenNames = const {};

  // ── "Catalogus"-state ────────────────────────────────────────────────
  List<Recipe> _catalogRecipes = const [];
  bool _catalogLoading = true;
  Object? _catalogError;

  @override
  void initState() {
    super.initState();
    _loadAllergenNames();
    _loadAiAvailability();
    _loadMine();
    _loadCatalog();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _search.dispose();
    super.dispose();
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
    if (await _loadMine() && mounted) {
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

  /// `GET /recipes?search=&category=` (+ best-effort
  /// ingredientennaam-lookups voor de kaart-labels). `true` = gelukt.
  Future<bool> _loadMine() async {
    setState(() {
      _mineLoading = true;
      _mineError = null;
    });
    try {
      final items = await _recipes.listHousehold(
        search: _search.text,
        category: _category,
      );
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
        _mine = items;
        _names = names;
        _productAllergens = allergens;
        _mineLoading = false;
      });
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() {
        _mineError = e;
        _mineLoading = false;
      });
      return false;
    }
  }

  /// `GET /recipes/catalog?search=&category=` (globale recepten;
  /// auth-only) + best-effort ingredientennaam-lookups (zelfde patroon
  /// als [_loadMine] — anders tonen de catalogus-kaarten en het
  /// detail-scherm de product-UUID's).
  Future<void> _loadCatalog() async {
    setState(() {
      _catalogLoading = true;
      _catalogError = null;
    });
    try {
      final items = await _recipes.catalog(
        search: _search.text,
        category: _category,
      );
      Map<String, String> names = _names;
      Map<String, List<String>> allergens = _productAllergens;
      final ids = {
        for (final r in items)
          for (final i in r.ingredients)
            if (i.productId != null) i.productId!,
      };
      if (ids.isNotEmpty) {
        try {
          names = {...names, ...await _catalog.namesFor(ids)};
        } catch (_) {
          // best-effort: de chips tonen dan de id zelf.
        }
        try {
          allergens = {...allergens, ...await _catalog.allergensFor(ids)};
        } catch (_) {
          // best-effort: het detail toont dan géén allergenen-sectie.
        }
      }
      if (!mounted) return;
      setState(() {
        _catalogRecipes = items;
        _names = names;
        _productAllergens = allergens;
        _catalogLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _catalogError = e;
        _catalogLoading = false;
      });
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
    if (await _loadMine() && mounted) {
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
    if (await _loadMine() && mounted) {
      AppSnackbar.showSuccess(context, '"${recipe.name}" verwijderd.');
    }
  }

  /// Tikken op een kaart → het **read-only** detail-scherm
  /// ([RecipeDetailSheet]): hoofd-foto, beschrijving, allergenen (unie
  /// over de ingrediënten), ingrediënten (namen) en stappen.
  /// "Kopieer" (globaal) of "Bewerk" (eigen) sluit eerst het scherm en
  /// voert de actie uit (zelfde callbacks als de kaart-knoppen).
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
        onFork: recipe.global
            ? () async {
                if (!mounted) return;
                Navigator.of(context).pop();
                await _fork(recipe);
              }
            : null,
        onEdit: recipe.global
            ? null
            : () async {
                if (!mounted) return;
                Navigator.of(context).pop();
                await _openForm(recipe: recipe);
              },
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

  /// `POST /recipes/{id}/fork`: een globaal recept kopiëren naar het
  /// eigen huishouden (nieuw id + `originRecipeId` = bron). Daarna
  /// terug naar "Mijn recepten" — de kopie staat daar.
  Future<void> _fork(Recipe recipe) async {
    try {
      await _recipes.fork(recipe.id);
    } on ApiException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, e.message);
      return;
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(
          context, 'Kopiëren mislukte. Probeer het opnieuw.');
      return;
    }
    if (!mounted) return;
    setState(() => _segment = 'mine');
    await _loadMine();
    if (mounted) {
      AppSnackbar.showSuccess(
          context,
          '"${recipe.name}" gekopieerd naar je eigen recepten.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isMine = _segment == 'mine';

    final Widget content;
    if (isMine) {
      if (_mineLoading) {
        content = const AppLoadingView();
      } else if (_mineError != null) {
        content = AppErrorRetry(
          message: _message(_mineError!),
          onRetry: _loadMine,
        );
      } else if (_mine.isEmpty) {
        content = _filtering
            ? const AppEmptyState(
                icon: Icons.search_off,
                title: 'Geen recepten gevonden.',
                subtitle: 'Pas de zoekterm of de categorie aan.',
              )
            : const AppEmptyState(
                icon: Icons.restaurant_menu,
                title: 'Nog geen recepten.',
                subtitle: 'Voeg je eerste eigen recept toe, of kopieer er '
                    'één uit de catalogus.',
              );
      } else {
        content = ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          itemCount: _mine.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) => RecipeCard(
            recipe: _mine[index],
            photoLoader: _files.fileBytes,
            productNames: _names,
            onTap: () => _openDetail(_mine[index]),
            onEdit: () => _openForm(recipe: _mine[index]),
            onDelete: () => _confirmDelete(_mine[index]),
          ),
        );
      }
    } else {
      if (_catalogLoading) {
        content = const AppLoadingView();
      } else if (_catalogError != null) {
        content = AppErrorRetry(
          message: _message(_catalogError!),
          onRetry: _loadCatalog,
        );
      } else if (_catalogRecipes.isEmpty) {
        content = _filtering
            ? const AppEmptyState(
                icon: Icons.search_off,
                title: 'Geen recepten gevonden.',
                subtitle: 'Pas de zoekterm of de categorie aan.',
              )
            : const AppEmptyState(
                icon: Icons.menu_book_outlined,
                title: 'De catalogus is (nog) leeg.',
                subtitle: 'Globale recepten verschijnen hier zodra ze zijn '
                    'toegevoegd.',
              );
      } else {
        content = ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          itemCount: _catalogRecipes.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) => RecipeCard(
            recipe: _catalogRecipes[index],
            photoLoader: _files.fileBytes,
            productNames: _names,
            onTap: () => _openDetail(_catalogRecipes[index]),
            onFork: () => _fork(_catalogRecipes[index]),
          ),
        );
      }
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                value: 'mine',
                icon: Icon(Icons.restaurant_menu_outlined),
                label: Text('Mijn recepten'),
              ),
              ButtonSegment(
                value: 'catalog',
                icon: Icon(Icons.menu_book_outlined),
                label: Text('Catalogus'),
              ),
            ],
            selected: {_segment},
            onSelectionChanged: (selection) {
              setState(() => _segment = selection.first);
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
            hint: 'Bijv. kipstoofpot of shake',
            onChanged: _searchChanged,
          ),
        ),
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
                    selected: _category == null,
                    onSelected: (_) {
                      // Alleen actief als er daadwerkelijk een
                      // categorie geselecteerd is (anders is "Alle"
                      // al de actieve staat).
                      if (_category != null) {
                        _toggleCategory(_category!);
                      }
                    },
                  ),
                ),
                for (final entry in recipeCategoryLabels.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(entry.value),
                      selected: _category == entry.key,
                      onSelected: (_) => _toggleCategory(entry.key),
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
              if (isMine && !_mineLoading && _mineError == null) ...[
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
