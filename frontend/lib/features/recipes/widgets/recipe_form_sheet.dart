import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/validators/validators.dart';
import 'package:frontend/core/widgets/app_form_sheet.dart';
import 'package:frontend/core/widgets/app_section_header.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/core/widgets/error_box.dart';
import 'package:frontend/features/files/services/file_service.dart';
import 'package:frontend/features/recipes/services/recipe_service.dart';
import 'package:frontend/features/settings/models/product.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';
import 'package:frontend/features/settings/widgets/avatar_picker_sheet.dart';

import '../models/recipe.dart';
import 'ingredient_picker_sheet.dart';
import 'recipe_card.dart';

/// Recept-formulier (API.md §4) als **bottom sheet** ([AppFormSheet],
/// keyboard-aware): naam (verplicht), beschrijving, porties (verplicht),
/// prep/bak-tijd (optioneel), ingrediënten (catalogus-producten via
/// [IngredientPickerSheet], met hoeveelheid + eenheid) en bereidingsstappen.
///
/// `recipe == null` = nieuw recept (`POST /recipes`, foto-galerij nadien
/// via `PUT /recipes/{id}/photos` — API.md §4 kent géén foto-veld in de
/// create-body); anders wijzigen (`PATCH /recipes/{id}` — het formulier
/// stuwt **alle** velden expliciet, het bezit de volledige staat;
/// `0` = minuten wissen, lege lijsten = wissen alle).
///
/// Foto-galerij (API.md §7, scope `recipes`): elke foto wordt direct
/// geüpload bij het kiezen (zelfde patroon als de productfoto-flow);
/// de refs + hoofd-foto-kies worden bij "Bewaren" in één `PUT`-call
/// verstuurd (volledige vervanging).
class RecipeFormSheet extends StatefulWidget {
  const RecipeFormSheet({
    super.key,
    required this.service,
    required this.catalog,
    required this.files,
    required this.pickPhoto,
    this.recipe,
  });

  /// De `POST`/`PATCH`/`PUT photos`-calls (API.md §4).
  final RecipeService service;

  /// Bron van de ingrediënt-catalogus ([IngredientPickerSheet]).
  final ProductCatalogService catalog;

  /// Upload/ophalen/verwijderen van receptfoto's (API.md §7).
  final FileService files;

  /// Galerij/camera → de gekozen afbeelding als bytes; `null` =
  /// geannuleerd. Product: [recipeFormPickPhoto]; tests injecteren een
  /// fake (geen platform-kanaal in unit-tests).
  final Future<List<int>?> Function(AvatarSource) pickPhoto;

  /// `null` = nieuw recept; anders de te wijzigen (eigen) recept.
  final Recipe? recipe;

  @override
  State<RecipeFormSheet> createState() => _RecipeFormSheetState();
}

/// Ingrediënt-draft in het formulier: product (catalogus) + de twee
/// invulbare velden (hoeveelheid, eenheid).
class _IngredientDraft {
  _IngredientDraft({
    required this.productId,
    required this.name,
    required String initialUnit,
    String initialQuantity = '',
  })  : quantity = TextEditingController(text: initialQuantity),
        unit = TextEditingController(text: initialUnit);

  final String productId;
  String name; // bij edit: gevuld met de catalogus-naam (niet de id)
  final TextEditingController quantity;
  final TextEditingController unit;

  String get unitText => unit.text.trim();

  void dispose() {
    quantity.dispose();
    unit.dispose();
  }
}

/// Stap-draft in het formulier (API.md §4 `steps: [string]`).
class _StepDraft {
  _StepDraft() : text = TextEditingController();

  final TextEditingController text;

  String get stepText => text.text.trim();

  void dispose() => text.dispose();
}

class _RecipeFormSheetState extends State<RecipeFormSheet> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _portions;
  late final TextEditingController _prepMinutes;
  late final TextEditingController _cookMinutes;

  final List<_IngredientDraft> _ingredients = [];
  final List<_StepDraft> _steps = [];

  /// Foto-refs in opslaggvolgorde (API.md §4 `photoRefs[]`); [mainPhoto]
  /// is de hoofd-foto (`null` = geen expliciete keuze).
  List<String> _photoRefs = [];
  String? _mainPhoto;

  bool _busy = false;
  bool _uploadingPhoto = false;
  String? _formError;

  /// Een [double]-hoeveelheid netjes opmaken voor een tekstveld:
  /// gehele getallen zonder decimale (800.0 → "800"), overige met één
  /// decimaal (1.5 → "1.5").
  static String _formatQuantity(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  @override
  void initState() {
    super.initState();
    final recipe = widget.recipe;
    _name = TextEditingController(text: recipe?.name ?? '');
    _description = TextEditingController(text: recipe?.description ?? '');
    _portions = TextEditingController(
        text: recipe?.portions?.toString() ?? '');
    _prepMinutes =
        TextEditingController(text: recipe?.prepMinutes?.toString() ?? '');
    _cookMinutes =
        TextEditingController(text: recipe?.cookMinutes?.toString() ?? '');
    for (final i in recipe?.ingredients ?? const <RecipeIngredient>[]) {
      _ingredients.add(_IngredientDraft(
        productId: i.productId ?? '',
        name: i.displayLabel(null),
        initialUnit: i.unit,
        initialQuantity: _formatQuantity(i.quantity),
      ));
    }
    _steps.addAll([for (final s in recipe?.steps ?? const <String>[])
      _StepDraft()..text.text = s]);
    _photoRefs = [for (final p in recipe?.photoRefs ?? const <RecipePhoto>[])
      p.ref];
    _mainPhoto = recipe?.mainPhotoRef;
    _resolveIngredientNames();
  }

  /// Bij het wijzigen van een recept staan in `recipe.ingredients` de
  /// product-**ids** (UUID's) — het label mag de naam zijn. De catalogus
  /// lost die best-effort op ([ProductCatalogService.namesFor]); gelukt
  /// → de rij-rij wordt ter plekke bijgewerkt. Mislukte lookups houden
  /// de id als fallback-label (zelfde conventie als de kaarten).
  Future<void> _resolveIngredientNames() async {
    final ids = {
      for (final d in _ingredients)
        if (d.productId.isNotEmpty) d.productId,
    };
    if (ids.isEmpty) return;
    try {
      final names = await widget.catalog.namesFor(ids);
      if (!mounted || names.isEmpty) return;
      setState(() {
        for (final d in _ingredients) {
          final name = names[d.productId];
          if (name != null) d.name = name;
        }
      });
    } catch (_) {
      // Best-effort: de labels blijven de ids (of `customName`).
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _portions.dispose();
    _prepMinutes.dispose();
    _cookMinutes.dispose();
    for (final d in _ingredients) {
      d.dispose();
    }
    for (final s in _steps) {
      s.dispose();
    }
    super.dispose();
  }

  // ── Ingrediënten ─────────────────────────────────────────────────────

  /// "Ingrediënt toevoegen" → de [IngredientPickerSheet] (catalogus);
  /// het gekozen product wordt een rij (eenheid = het product's
  /// basis-eenheid, al ingevuld).
  Future<void> _addIngredient() async {
    final product = await showModalBottomSheet<Product>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => IngredientPickerSheet(
          catalog: widget.catalog, files: widget.files),
    );
    if (product == null || !mounted) return;
    setState(() {
      _ingredients
          .add(_IngredientDraft(productId: product.id, name: product.name,
              initialUnit: product.unit));
    });
  }

  void _removeIngredient(int index) {
    _ingredients.removeAt(index).dispose();
    setState(() {});
  }

  // ── Stappen ──────────────────────────────────────────────────────────

  void _addStep() => setState(() => _steps.add(_StepDraft()));

  void _removeStep(int index) {
    _steps.removeAt(index).dispose();
    setState(() {});
  }

  void _moveStep(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _steps.length) return;
    final moved = _steps.removeAt(index);
    _steps.insert(target, moved);
    setState(() {});
  }

  // ── Foto's (API.md §7, scope recipes) ────────────────────────────────

  /// "Foto toevoegen"-tile → kiesdialoog (galerij/camera —
  /// [showAvatarPicker]) → bytes → lokale validatie (JPG/PNG, ≤ 8 MB) →
  /// `POST /files` (`scope=recipes`) → de ref in de form-state. De eerste
  /// foto wordt automatisch de hoofd-foto.
  Future<void> _addPhoto() async {
    final choice = await showAvatarPicker(
      context,
      hasAvatar: false,
      title: 'Foto toevoegen',
    );
    if (choice == null || !mounted) return;
    if (choice == AvatarSource.clear) return; // geen clear-optie hier

    List<int> bytes;
    try {
      final picked = await widget.pickPhoto(choice);
      if (!mounted) return;
      if (picked == null) return; // geannuleerd
      bytes = picked;
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(
          context, 'De galerij of camera is niet beschikbaar op dit apparaat.');
      return;
    }

    setState(() => _uploadingPhoto = true);
    try {
      final contentType = FileService.validateAvatarBytes(bytes);
      final ref = await widget.files.upload(
        bytes: bytes,
        filename: contentType == 'image/png' ? 'recept.png' : 'recept.jpg',
        contentType: contentType,
        scope: 'recipes',
      );
      if (!mounted) return;
      setState(() {
        _photoRefs = [..._photoRefs, ref];
        _mainPhoto ??= ref; // eerste foto = standaard-hoofd-foto
      });
      AppSnackbar.showSuccess(context, 'Foto toegevoegd.');
    } on AvatarValidationException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, e.message);
    } on ApiException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(
          context, 'De foto kon niet worden geupload. Probeer het opnieuw.');
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  void _removePhoto(String ref) {
    setState(() {
      _photoRefs = [for (final r in _photoRefs) if (r != ref) r];
      if (_mainPhoto == ref) {
        _mainPhoto = _photoRefs.isNotEmpty ? _photoRefs.first : null;
      }
    });
    // Best-effort opruimen van het bestand (API.md §7): de recept-state
    // is de bron van waarheid, een verweesd bestand is hooguit opslag-kost.
    unawaited(widget.files.deleteFile(ref).catchError((_) {}));
  }

  void _setMainPhoto(String ref) {
    setState(() => _mainPhoto = ref);
  }

  // ── Bewaren ──────────────────────────────────────────────────────────

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final name = _name.text.trim();
    // De validators hebben naam/porties/minuten/ingrediënten al
    // gecontroleerd — hier alleen nog parsen.
    final portions = int.tryParse(_portions.text.trim())!;
    final prep = _parseMinutes(_prepMinutes.text);
    final cook = _parseMinutes(_cookMinutes.text);

    final ingredients = <RecipeIngredient>[];
    for (final d in _ingredients) {
      final q = double.tryParse(d.quantity.text.trim().replaceAll(',', '.'))!;
      ingredients.add(RecipeIngredient(
        productId: d.productId.isEmpty ? null : d.productId,
        quantity: q,
        unit: d.unitText,
      ));
    }
    final steps = [
      for (final s in _steps) s.stepText
    ].where((s) => s.isNotEmpty).toList();
    final description = _description.text.trim();

    setState(() {
      _formError = null;
      _busy = true;
    });
    try {
      if (widget.recipe != null) {
        final r = widget.recipe!;
        await widget.service.update(
          r.id,
          name: name,
          description: description, // '' = wissen (tri-state)
          ingredients: ingredients, // leeg = wissen alle
          steps: steps, // leeg = wissen alle
          portions: portions,
          prepMinutes: prep ?? 0, // 0 = wissen
          cookMinutes: cook ?? 0,
        );
        if (_galleryChanged(r)) {
          await widget.service.updatePhotos(
            r.id,
            photoRefs: _photoRefs,
            mainPhotoRef: _mainPhoto,
          );
        }
      } else {
        final created = await widget.service.create(
          name: name,
          description: description.isEmpty ? null : description,
          ingredients: ingredients,
          steps: steps,
          portions: portions,
          prepMinutes: prep,
          cookMinutes: cook,
        );
        if (_photoRefs.isNotEmpty) {
          await widget.service.updatePhotos(
            created.id,
            photoRefs: _photoRefs,
            mainPhotoRef: _mainPhoto,
          );
        }
      }
      if (!mounted) return;
      // Sluit; de roepende pagina ververs de lijst en toont de bevestiging.
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _formError = e.message;
        _busy = false;
      });
    } on NetworkException {
      if (!mounted) return;
      setState(() {
        _formError = 'Gateway niet bereikbaar — check de server-URL.';
        _busy = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _formError = 'Iets ging mis. Probeer het opnieuw.';
        _busy = false;
      });
    }
  }

  /// Veilig parsen (de [Validators.nonNegativeInt]-validator in het
  /// formulier heeft ongeldige invoer al geweigerd).
  int? _parseMinutes(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return null;
    final v = int.tryParse(t);
    return (v == null || v < 0) ? null : v;
  }

  /// Zonder ref-verandering én zonder hoofd-foto-verandering = géén
  /// `PUT photos` nodig (bespaart een call bij een louter tekst-wijziging).
  bool _galleryChanged(Recipe original) {
    final oldRefs = original.photoRefs.map((p) => p.ref).toSet();
    final newRefs = _photoRefs.toSet();
    if (oldRefs.length != newRefs.length) return true;
    for (final ref in newRefs) {
      if (!oldRefs.contains(ref)) return true;
    }
    return original.mainPhotoRef != _mainPhoto;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isEdit = widget.recipe != null;
    return AppFormSheet(
      title: isEdit ? 'Recept wijzigen' : 'Recept toevoegen',
      subtitle: isEdit
          ? 'Naam, beschrijving, porties, ingrediënten, stappen en foto\'s '
              'van "${widget.recipe!.name}" bijwerken.'
          : 'Naam en porties zijn verplicht; de rest is optioneel. '
              'Ingrediënten kies je uit de productcatalogus.',
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Annuleren'),
        ),
        FilledButton.icon(
          onPressed: _busy ? null : _submit,
          icon: _busy
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(isEdit ? Icons.save_outlined : Icons.add),
          label: Text(isEdit ? 'Bewaren' : 'Toevoegen'),
        ),
      ],
      child: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppTextField(
              controller: _name,
              label: 'Naam',
              icon: Icons.restaurant_menu_outlined,
              hint: 'bijv. kipstoofpot, banaanpannenkoeken',
              validator: Validators.required(message: 'Geef het recept een naam.'),
            ),
            const SizedBox(height: 16),
            AppTextField(
              controller: _description,
              label: 'Beschrijving',
              maxLines: 3,
              hint: 'optioneel — wat maakt dit recept bijzonder?',
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: AppTextField(
                    controller: _portions,
                    label: 'Porties',
                    keyboardType: TextInputType.number,
                    validator: Validators.positiveInt(
                        requiredMessage: 'Minimaal 1 portie.'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppTextField(
                    controller: _prepMinutes,
                    label: 'Prep (min)',
                    keyboardType: TextInputType.number,
                    validator: Validators.nonNegativeInt(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AppTextField(
                    controller: _cookMinutes,
                    label: 'Bakken (min)',
                    keyboardType: TextInputType.number,
                    validator: Validators.nonNegativeInt(),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 20),
          AppSectionHeader(
            title: 'Ingrediënten',
            icon: Icons.shopping_basket_outlined,
            subtitle:
                'Producten uit de catalogus — met hoeveelheid en eenheid.',
          ),
          const SizedBox(height: 8),
          if (_ingredients.isEmpty)
            Text(
              'Nog geen ingrediënten.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          for (final (index, draft) in _ingredients.indexed) ...[
            if (index > 0) const SizedBox(height: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        draft.name,
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Ingrediënt verwijderen',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: _busy ? null : () => _removeIngredient(index),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: AppTextField(
                        controller: draft.quantity,
                        label: 'Hoeveelheid',
                        keyboardType:
                            const TextInputType.numberWithOptions(
                                decimal: true),
                        validator: Validators.positiveNumber(
                            invalidMessage:
                                'Hoeveelheid moet een getal groter dan 0 zijn.',
                            notPositiveMessage:
                                'Hoeveelheid moet groter dan 0 zijn.'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: AppTextField(
                        controller: draft.unit,
                        label: 'Eenheid',
                        validator: Validators.required(
                            message: 'Een eenheid is nodig.'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _busy ? null : _addIngredient,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Ingrediënt toevoegen'),
            ),
          ),
          const SizedBox(height: 16),
          AppSectionHeader(
            title: 'Bereidingsstappen',
            icon: Icons.playlist_add_check,
            subtitle: 'Stap voor stap — de volgorde kan je aanpassen.',
          ),
          const SizedBox(height: 8),
          if (_steps.isEmpty)
            Text(
              'Nog geen stappen.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          for (final (index, step) in _steps.indexed) ...[
            if (index > 0) const SizedBox(height: 8),
            Row(
              children: [
                SizedBox(
                  width: 24,
                  child: Text('${index + 1}.'),
                ),
                Expanded(
                  child: AppTextField(
                    controller: step.text,
                    label: 'Stap',
                    maxLines: 2,
                  ),
                ),
                IconButton(
                  tooltip: 'Stap omhoog',
                  icon: const Icon(Icons.arrow_upward, size: 18),
                  onPressed: index > 0
                      ? () => _moveStep(index, -1)
                      : null,
                ),
                IconButton(
                  tooltip: 'Stap omlaag',
                  icon: const Icon(Icons.arrow_downward, size: 18),
                  onPressed: index < _steps.length - 1
                      ? () => _moveStep(index, 1)
                      : null,
                ),
                IconButton(
                  tooltip: 'Stap verwijderen',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: _busy ? null : () => _removeStep(index),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _busy ? null : _addStep,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Stap toevoegen'),
            ),
          ),
          const SizedBox(height: 16),
          AppSectionHeader(
            title: "Foto's",
            icon: Icons.photo_library_outlined,
            subtitle:
                'Tot een paar foto\'s — tik op een foto om deze de hoofd-foto '
                'te maken (ster).',
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final ref in _photoRefs)
                _GalleryTile(
                  ref: ref,
                  loader: widget.files.fileBytes,
                  isMain: _mainPhoto == ref,
                  onSelectMain: _setMainPhoto,
                  onRemove: _removePhoto,
                ),
              Tooltip(
                message: 'Foto toevoegen',
                child: GestureDetector(
                  onTap:
                      _busy || _uploadingPhoto ? null : _addPhoto,
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: theme.colorScheme.outlineVariant),
                    ),
                    child: Center(
                      child: _uploadingPhoto
                          ? const CircularProgressIndicator(strokeWidth: 2)
                          : Icon(
                              Icons.add_photo_alternate_outlined,
                              size: 26,
                              color: theme.colorScheme.outline,
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_formError != null) ...[
            const SizedBox(height: 8),
            ErrorBox(message: _formError!),
          ],
          ],
        ),
      ),
    );
  }
}

/// Een foto-tile in de galerij: afbeelding (via [loader]), een ster
/// (hoofd-foto-markering — tikken = als hoofd-foto kiezen) en een
/// verwijderen-badge.
class _GalleryTile extends StatelessWidget {
  const _GalleryTile({
    required this.ref,
    required this.loader,
    required this.isMain,
    required this.onSelectMain,
    required this.onRemove,
  });

  final String ref;
  final Future<Uint8List?> Function(String ref)? loader;
  final bool isMain;
  final ValueChanged<String> onSelectMain;
  final ValueChanged<String> onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          onTap: () => onSelectMain(ref),
          child: RecipePhotoTile(ref: ref, loader: loader, size: 64),
        ),
        Positioned(
          top: 2,
          right: 2,
          child: GestureDetector(
            onTap: () => onSelectMain(ref),
            child: Icon(
              isMain ? Icons.star : Icons.star_border,
              size: 18,
              color: isMain
                  ? const Color(0xFFFFC107)
                  : theme.colorScheme.outline,
            ),
          ),
        ),
        Positioned(
          top: -8,
          right: -8,
          child: GestureDetector(
            onTap: () => onRemove(ref),
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: theme.colorScheme.error,
                shape: BoxShape.circle,
                border: Border.all(color: theme.colorScheme.surface, width: 1.5),
              ),
              child: Icon(Icons.close,
                  size: 12, color: theme.colorScheme.onError),
            ),
          ),
        ),
      ],
    );
  }
}

/// Product-implementatie van [RecipeFormSheet.pickPhoto]: galerij of
/// camera → de afbeelding als bytes. `maxWidth`/`imageQuality` houden
/// de upload klein (AGENTS.md: compressie ≤ 8 MB); de harde checks
/// (JPG/PNG, 8 MB) staan in [FileService.validateAvatarBytes].
/// `null` = gebruiker annuleerde.
Future<List<int>?> recipeFormPickPhoto(AvatarSource source) async {
  final picker = ImagePicker();
  final picked = await picker.pickImage(
    source: source == AvatarSource.gallery
        ? ImageSource.gallery
        : ImageSource.camera,
    maxWidth: 2048,
    imageQuality: 85,
  );
  if (picked == null) return null;
  return picked.readAsBytes();
}
