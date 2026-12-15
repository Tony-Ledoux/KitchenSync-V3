import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_chip_row.dart';
import 'package:frontend/core/widgets/app_form_sheet.dart';
import 'package:frontend/core/widgets/app_section_header.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/core/widgets/error_box.dart';
import 'package:frontend/features/files/services/file_service.dart';
import 'package:frontend/features/products/services/household_product_service.dart';
import 'package:frontend/features/products/widgets/product_card.dart';
import 'package:frontend/features/settings/models/product.dart';
import 'package:frontend/features/settings/models/storage_location.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/widgets/allergen_icon.dart';
import 'package:frontend/features/settings/widgets/allergen_picker_dialog.dart';
import 'package:frontend/features/settings/widgets/avatar_picker_sheet.dart';

/// Duuropties voor de opslagregels (ISO-8601, zoals API.md §4 en de
/// ge-seedde catalogus: `PT12H` … `P36M`).
const List<(String iso, String label)> _durationOptions = [
  ('PT12H', '12 uur'),
  ('PT24H', '24 uur'),
  ('P2D', '2 dagen'),
  ('P3D', '3 dagen'),
  ('P7D', '1 week'),
  ('P14D', '2 weken'),
  ('P1M', '1 maand'),
  ('P3M', '3 maanden'),
  ('P6M', '6 maanden'),
  ('P12M', '12 maanden'),
  ('P24M', '24 maanden'),
  ('P36M', '36 maanden'),
];

/// Product-formulier (API.md §4, v0.1.15/16) als **bottom sheet**
/// ([AppFormSheet], keyboard-aware): naam + categorie + eenheid
/// (verplicht) en foto, allergenen en opslagregels (optioneel).
/// `product == null` = nieuw product (`POST /recipes/products`);
/// anders wijzigen (`PATCH /recipes/products/{id}` — het formulier stuurt
/// **alle** velden expliciet, het bezit de volledige staat).
///
/// Foto-flow (API.md §7, zelfde patroon als de avatar-flow):
/// kiesdialoog (galerij/camera/wissen — [showAvatarPicker]) →
/// bytes → lokale validatie (JPG/PNG, ≤ 8 MB) → `POST /files`
/// (`scope=products`) → de ref komt in het product bij "Bewaren".
/// Een vervangen foto van het oude product wordt na succes best-effort
/// opgeruimd (`DELETE /files/…`).
class ProductFormSheet extends StatefulWidget {
  const ProductFormSheet({
    super.key,
    required this.service,
    required this.categories,
    required this.allergenService,
    required this.files,
    required this.pickPhoto,
    this.product,
  });

  /// De `POST`/`PATCH`-calls (API.md §4 productcatalogus).
  final HouseholdProductService service;

  /// Categorie-masterlist (`GET /recipes/product-categories`).
  final List<ProductCategory> categories;

  /// Bron van de allergen-masterlist (de [AllergenPickerDialog]).
  final AllergenMasterService allergenService;

  /// Upload/ophalen/verwijderen van productfoto's (API.md §7).
  final FileService files;

  /// Galerij/camera → de gekozen afbeelding als bytes; `null` =
  /// geannuleerd. Product: [imagePickerPickPhoto]; tests injecteren een
  /// fake (geen platform-kanaal in unit-tests).
  final Future<List<int>?> Function(AvatarSource) pickPhoto;

  /// `null` = nieuw product; anders de te wijzigen (eigen) product.
  final Product? product;

  @override
  State<ProductFormSheet> createState() => _ProductFormSheetState();
}

class _ProductFormSheetState extends State<ProductFormSheet> {
  bool _isEdit = false;

  late final TextEditingController _name;
  late final TextEditingController _unit;
  late String? _category;

  /// **Mutabel**: de allergen-picker ("Beheren") en het verwijderen van
  /// een chip herschrijven dit veld — met `late final` gaf elke wijziging
  /// een `LateInitializationError` (de crash bij "allergenen toewijzen").
  late List<String> _allergens;
  Map<String, String> _allergenNames = {};

  /// **Mutabel**: de voorkeurslocatie-chips schakelen bij een tik (zou
  /// met `late final` dezelfde crash geven — de chips waren "locked").
  late StorageLocationType _preferred;
  late Map<StorageLocationType, String> _closed;
  late Map<StorageLocationType, String> _open;
  String? _photoRef;

  bool _busy = false;
  String? _nameError;
  String? _categoryError;
  String? _unitError;
  String? _formError;

  _ProductFormSheetState();

  @override
  void initState() {
    super.initState();
    final product = widget.product;
    _isEdit = product != null;
    _name = TextEditingController(text: product?.name ?? '');
    _unit = TextEditingController(text: product?.unit ?? '');
    _category = product?.category;
    _allergens = List.of(product?.allergens ?? const []);
    _preferred =
        product?.storage?.preferred ?? StorageLocationType.kast;
    _closed = Map.of(product?.storage?.closed ?? const {});
    _open = Map.of(product?.storage?.open ?? const {});
    _photoRef = product?.photoRef;
    _loadAllergenNames();
  }

  @override
  void dispose() {
    _name.dispose();
    _unit.dispose();
    super.dispose();
  }

  /// Masterlist-laden voor de chip-namen (id → naam); best-effort —
  /// bij een laadfout tonen de chips de slug zelf (zelfde fallback
  /// als het profielscherm).
  Future<void> _loadAllergenNames() async {
    try {
      final list = await widget.allergenService.listAllergens();
      if (!mounted) return;
      setState(() {
        _allergenNames = {for (final a in list) a.id: a.name};
      });
    } catch (_) {
      // negeren: fallback = de slug.
    }
  }

  // ── Foto (API.md §7) ──────────────────────────────────────────────────

  /// Tik op "Foto wijzigen" → kiesdialoog (galerij/camera/wissen) →
  /// galerij/camera: bytes → lokale validatie → `POST /files`
  /// (`scope=products`) → de ref in de form-state (geëindigd bij "Bewaren").
  Future<void> _changePhoto() async {
    final hasPhoto = _photoRef != null && _photoRef!.isNotEmpty;
    final choice = await showAvatarPicker(
      context,
      hasAvatar: hasPhoto,
      title: 'Foto wijzigen',
      clearLabel: 'Foto verwijderen',
    );
    if (choice == null || !mounted) return;
    if (choice == AvatarSource.clear) {
      setState(() => _photoRef = null);
      return;
    }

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

    setState(() => _busy = true);
    try {
      final contentType = FileService.validateAvatarBytes(bytes);
      final ref = await widget.files.uploadProductPhoto(
        bytes: bytes,
        filename: contentType == 'image/png' ? 'product.png' : 'product.jpg',
        contentType: contentType,
      );
      if (!mounted) return;
      setState(() => _photoRef = ref);
      AppSnackbar.showSuccess(context, 'Foto geupload.');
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
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── Allergenen ────────────────────────────────────────────────────────

  /// Allergen-kiesdialoog ([AllergenPickerDialog], zelfde als profiel):
  /// retourneert de volledige nieuwe selectie; `null` = ongewijzigd.
  Future<void> _openAllergenPicker() async {
    final result = await showModalBottomSheet<List<String>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => AllergenPickerDialog(
        service: widget.allergenService,
        selected: _allergens,
      ),
    );
    if (result != null && mounted) {
      setState(() => _allergens = List.of(result));
    }
  }

  // ── Opslagregels ──────────────────────────────────────────────────────

  /// Regel-dropdown voor één (locatie, toestand)-kombinatie:
  /// "Niet hier opslaan" (afwezig), — gesloten — "Tot de vervaldatum"
  /// (`EXP`), én de duurkeuzelijst. Een bestaande waarde buiten de
  /// keuzelijst (bv. `P30D`) blijft selecteerbaar (geformatteerd),
  /// zodat wijzigen niet verliest. [label] = de toestand ("Gesloten" /
  /// "Na openen"); de locatie zelf is de groepering erboven.
  Widget _ruleDropdown({
    required String label,
    required StorageLocationType type,
    required bool allowExp,
    required Map<StorageLocationType, String> rules,
  }) {
    final current = rules[type] ?? '';
    final items = <DropdownMenuItem<String>>[
      const DropdownMenuItem(value: '', child: Text('Niet hier opslaan')),
      if (allowExp)
        const DropdownMenuItem(
            value: 'EXP', child: Text('Tot de vervaldatum')),
      for (final (iso, naam) in _durationOptions)
        DropdownMenuItem(value: iso, child: Text(naam)),
    ];
    final known = {'', 'EXP', for (final o in _durationOptions) o.$1};
    if (current.isNotEmpty && !known.contains(current)) {
      items.add(DropdownMenuItem(
        value: current,
        child: Text(formatStorageDuration(current)),
      ));
    }
    return DropdownButtonFormField<String>(
      initialValue: current,
      decoration: InputDecoration(labelText: label),
      isExpanded: true,
      items: items,
      onChanged: _busy
          ? null
          : (value) {
              setState(() {
                final v = value ?? '';
                if (v.isEmpty) {
                  rules.remove(type);
                } else {
                  rules[type] = v;
                }
              });
            },
    );
  }

  // ── Bewaren ───────────────────────────────────────────────────────────

  Future<void> _submit() async {
    final name = _name.text.trim();
    final unit = _unit.text.trim();
    final category = _category;
    if (name.isEmpty) {
      setState(() => _nameError = 'Geef het product een naam.');
      return;
    }
    if (category == null || category.isEmpty) {
      setState(() => _categoryError = 'Kies een categorie uit de masterlist.');
      return;
    }
    if (unit.isEmpty) {
      setState(() => _unitError = 'Geef de basis-eenheid op (bv. stuks, gram).');
      return;
    }

    final storage = ProductStorage(
      preferred: _preferred,
      closed: _closed,
      open: _open.isEmpty ? null : _open,
    );

    setState(() {
      _formError = null;
      _busy = true;
    });
    try {
      if (_isEdit) {
        await widget.service.update(
          widget.product!.id,
          name: name,
          category: category,
          unit: unit,
          allergens: _allergens,
          photoRef: _photoRef,
          storage: storage,
        );
      } else {
        await widget.service.create(
          name: name,
          category: category,
          unit: unit,
          allergens: _allergens,
          photoRef: _photoRef,
          storage: storage,
        );
      }
      if (!mounted) return;
      // Best-effort opruimen van de vervangen foto van het oude product
      /// (avatar-flow patroon): een mislukte opruiming levert hooguit een
      // verweesd bestand op, géén onjuiste productstatus.
      final oldRef = widget.product?.photoRef;
      if (oldRef != null && oldRef.isNotEmpty && oldRef != _photoRef) {
        unawaited(widget.files.deleteFile(oldRef).catchError((_) {}));
      }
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppFormSheet(
      title: _isEdit ? 'Product wijzigen' : 'Product toevoegen',
      subtitle: _isEdit
          ? 'Naam, categorie, eenheid, foto, allergenen en opslagregels '
              'van "${widget.product!.name}" bijwerken.'
          : 'Naam, categorie en eenheid zijn verplicht. Foto, allergenen '
              'en opslagregels zijn optioneel.',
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
              : Icon(_isEdit ? Icons.save_outlined : Icons.add),
          label: Text(_isEdit ? 'Bewaren' : 'Toevoegen'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTextField(
            controller: _name,
            label: 'Naam',
            icon: Icons.category,
            hint: 'bijv. havermout, blik tomaten',
            error: _nameError,
            onChanged: (value) {
              if (_nameError != null) setState(() => _nameError = null);
            },
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String?>(
            initialValue: _category,
            decoration: const InputDecoration(labelText: 'Categorie'),
            isExpanded: true,
            items: [
              for (final c in widget.categories)
                DropdownMenuItem(
                  value: c.id,
                  child: Text(c.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: _busy
                ? null
                : (value) {
                    setState(() {
                      _category = value;
                      if (_categoryError != null) _categoryError = null;
                    });
                  },
          ),
          if (_categoryError != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _categoryError!,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.error),
              ),
            ),
          const SizedBox(height: 16),
          AppTextField(
            controller: _unit,
            label: 'Eenheid',
            icon: Icons.straighten,
            hint: 'basis-eenheid, bijv. stuks, gram, blik',
            error: _unitError,
            onChanged: (value) {
              if (_unitError != null) setState(() => _unitError = null);
            },
          ),
          const SizedBox(height: 16),
          AppSectionHeader(title: 'Foto', icon: Icons.photo_camera_outlined),
          const SizedBox(height: 8),
          Row(
            children: [
              ProductPhotoTile(
                ref: _photoRef,
                loader: widget.files.fileBytes,
                size: 56,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _changePhoto,
                  icon: _busy
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.photo_camera_outlined, size: 18),
                  label: Text(
                      _photoRef == null ? 'Foto toevoegen' : 'Foto wijzigen'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          AppSectionHeader(
            title: 'Allergenen',
            icon: Icons.health_and_safety,
            subtitle:
                'Allergenen in dit product (EU-14 masterlist) — toont bijv. '
                'op het receptenscherm.',
          ),
          const SizedBox(height: 8),
          AppChipRow(
            items: {for (final id in _allergens) id: _allergenNames[id] ?? id},
            avatars: {
              for (final id in _allergens)
                id: AllergenIcon(slug: id, size: 16),
            },
            emptyText: 'Geen allergenen.',
            onRemoved: (id) {
              setState(() => _allergens.removeWhere((x) => x == id));
            },
          ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _busy ? null : _openAllergenPicker,
              child: const Text('Beheren'),
            ),
          ),
          const SizedBox(height: 16),
          AppSectionHeader(
            title: 'Opslagregels',
            icon: Icons.inventory_2_outlined,
            subtitle:
                'Voorstel voor de vervaldatum per opslaglocatie: gesloten '
                'product en na openen. "Niet hier" = mag niet in die locatie.',
          ),
          const SizedBox(height: 8),
          Text(
            'Voorkeurslocatie',
            style: theme.textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final type in StorageLocationType.values)
                ChoiceChip(
                  label: Text(type.label),
                  avatar: Icon(type.icon, size: 18),
                  selected: _preferred == type,
                  onSelected: _busy
                      ? null
                      : (selected) {
                          if (selected) {
                            setState(() => _preferred = type);
                          }
                        },
                ),
            ],
          ),
          const SizedBox(height: 16),
          // Per opslaglocatie: de locatie als groepering, daaronder de
          // twee toestanden (gesloten product + na openen) — vóórheen
          // twee blokken die elk alle locaties lieten zien.
          for (final type in StorageLocationType.values) ...[
            Row(
              children: [
                Icon(type.icon, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  type.label,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 4),
            _ruleDropdown(
              label: 'Gesloten product',
              type: type,
              allowExp: true,
              rules: _closed,
            ),
            const SizedBox(height: 8),
            _ruleDropdown(
              label: 'Na openen',
              type: type,
              allowExp: false,
              rules: _open,
            ),
            const SizedBox(height: 16),
          ],
          if (_formError != null) ...[
            const SizedBox(height: 8),
            ErrorBox(message: _formError!),
          ],
        ],
      ),
    );
  }
}

/// Product-implementatie van [ProductFormSheet.pickPhoto]: [ImagePicker]
/// (galerij of camera) → de afbeelding als bytes.
///
/// `maxWidth`/`imageQuality` houden de upload klein (AGENTS.md:
/// compressie ≤ 8 MB); de harde checks (JPG/PNG, 8 MB) staan in
/// [FileService.validateAvatarBytes]. `null` = gebruiker annuleerde.
Future<List<int>?> imagePickerPickPhoto(AvatarSource source) async {
  final picked = await ImagePicker().pickImage(
    source: source == AvatarSource.gallery
        ? ImageSource.gallery
        : ImageSource.camera,
    maxWidth: 2048,
    imageQuality: 85,
  );
  if (picked == null) return null;
  return picked.readAsBytes();
}
