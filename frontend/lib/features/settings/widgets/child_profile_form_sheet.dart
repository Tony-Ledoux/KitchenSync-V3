import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/validators/validators.dart';
import 'package:frontend/core/widgets/app_chip_row.dart';
import 'package:frontend/core/widgets/app_date_field.dart';
import 'package:frontend/core/widgets/app_form_sheet.dart';
import 'package:frontend/core/widgets/app_section_header.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/core/widgets/error_box.dart';
import 'package:frontend/features/files/services/file_service.dart';
import 'package:frontend/features/settings/models/child_profile.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/services/household_service.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';
import 'package:frontend/features/settings/widgets/allergen_icon.dart';
import 'package:frontend/features/settings/widgets/allergen_picker_dialog.dart';
import 'package:frontend/features/settings/widgets/product_picker_sheet.dart';

/// Formulier voor één kindprofiel (API.md §3, v0.1.1 + v0.1.22):
/// **naam** (verplicht), **geboortedatum** (optioneel, datepicker),
/// **allergenen** (chips + masterlist-kieslijst) en
/// **te-venijden-producten** (chips + productpicker) — zelfde secties en
/// conventies als het volwassen profiel.
///
/// **Bottom sheet in plaats van `AlertDialog`** (Android): het
/// virtuele toetsenbord schuift een dialog vast en een veelvuldige
/// vorm **overloopt**; [AppFormSheet] is keyboard-aware (meeschuivende
/// actiebalk, scrollbare body, hoogte uit het zichtbare venster).
///
/// `child == null` = nieuw kind aanmaken (`POST …/children`); anders
/// wijzigen (`PATCH …/children/{id}`). Sluit met `pop(true)` na succes —
/// de roepende pagina ververs de lijst en toont de bevestiging.
class ChildProfileFormSheet extends StatefulWidget {
  const ChildProfileFormSheet({
    super.key,
    required this.service,
    required this.allergens,
    required this.products,
    required this.files,
    required this.householdId,
    this.child,
  });

  /// De `POST`/`PATCH`-calls (API.md §3 kindprofielen).
  final HouseholdService service;

  /// Bron van de allergen-masterlist (chip-namen + kiesdialoog).
  final AllergenMasterService allergens;

  /// Bron van de productcatalogus (API.md §4): chip-namen + picker.
  final ProductCatalogService products;

  /// Media (API.md §7): laadt de productfoto's in de picker
  /// (`photoLoader` → [ProductPickerSheet]) — zelfde als het volwassen
  /// profiel.
  final FileService files;

  /// Het huishouden waar het profiel bij hoort (actief huishouden).
  final String householdId;

  /// `null` = nieuw kind; anders het te wijzigen profiel.
  final ChildProfile? child;

  @override
  State<ChildProfileFormSheet> createState() => _ChildProfileFormSheetState();
}

class _ChildProfileFormSheetState extends State<ChildProfileFormSheet> {
  final _formKey = GlobalKey<FormState>();

  bool get _isEdit => widget.child != null;

  late final TextEditingController _name =
      TextEditingController(text: widget.child?.name ?? '');

  /// Toontekst van het datum-veld (dd/mm/jjjj); de waarde zelf zit in
  /// [_birthDate].
  late final TextEditingController _birthDateCtrl =
      TextEditingController(text: _initialBirthDateText());

  /// Geboortedatum; ISO `YYYY-MM-DD` (API.md §3); `null` = niet opgegeven.
  late DateTime? _birthDate = DateTime.tryParse(widget.child?.birthDate ?? '');

  /// Werkselectie allergenen (masterlist-ids).
  late List<String> _allergens =
      List.of(widget.child?.allergens ?? const <String>[]);

  /// Werkselectie te-venijden-producten (product-ids, v0.1.22).
  late List<String> _avoidProducts =
      List.of(widget.child?.avoidProducts ?? const <String>[]);

  /// Chip-namen (`id` → `name`); onbekende ids tonen de id/slug zelf
  /// (zelfde fallback als de profielpagina).
  Map<String, String> _allergenNames = const {};
  Map<String, String> _avoidNames = const {};

  bool _working = false;
  String? _formError;

  @override
  void initState() {
    super.initState();
    _loadAllergenNames();
    _loadAvoidProductNames();
  }

  @override
  void dispose() {
    _name.dispose();
    _birthDateCtrl.dispose();
    super.dispose();
  }

  /// `dd/mm/jjjj` (leeg bij `null`) — toonvorm in het veld; de server
  /// spreekt ISO (zie [_birthDateIso]).
  String _initialBirthDateText() {
    final d = _birthDate;
    return d == null ? '' : _formatDate(d);
  }

  String _formatDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/${d.year}';

  /// `YYYY-MM-DD` — **niet** `toIso8601String()` (die levert een full
  /// datetime op die de server afwijst; hetzelfde als de profielpagina).
  String? get _birthDateIso {
    final d = _birthDate;
    if (d == null) return null;
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  /// Masterlist laden voor de **chip-namen** (id → menselijke naam).
  /// Best-effort: bij een laadfout tonen de chips de slug zelf.
  Future<void> _loadAllergenNames() async {
    try {
      final list = await widget.allergens.listAllergens();
      if (!mounted) return;
      setState(() {
        _allergenNames = {for (final a in list) a.id: a.name};
      });
    } catch (_) {
      // negeren: fallback = de slug.
    }
  }

  /// Chip-namen van de te-venijden-producten via de **deelbare**
  /// bulk-lookup (brede catalogus-ophaling + per-id fallback; zie
  /// [ProductCatalogService.namesFor]).
  Future<void> _loadAvoidProductNames() async {
    if (_avoidProducts.isEmpty) {
      return;
    }
    final names = await widget.products.namesFor(_avoidProducts);
    if (!mounted) return;
    setState(() {
      _avoidNames = names;
    });
  }

  void _removeAllergen(String id) {
    setState(() {
      _allergens.removeWhere((a) => a == id);
    });
  }

  void _removeAvoidProduct(String id) {
    setState(() {
      _avoidProducts.removeWhere((p) => p == id);
    });
  }

  /// De picker retourneert de **volledige nieuwe selectie** (toogled,
  /// toegevoegd én verwijderd); `null` = "Annuleren" → niets doen.
  Future<void> _openAllergenPicker() async {
    final selection = await showModalBottomSheet<List<String>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (dialogContext) => AllergenPickerDialog(
        service: widget.allergens,
        selected: _allergens,
      ),
    );
    if (selection == null || !mounted) return;
    setState(() {
      _allergens = List.of(selection);
    });
  }

  Future<void> _openProductPicker() async {
    final selection = await showModalBottomSheet<List<String>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (dialogContext) => ProductPickerSheet(
        service: widget.products,
        selected: _avoidProducts,
        photoLoader: widget.files.avatarBytes,
      ),
    );
    if (selection == null || !mounted) return;
    setState(() {
      _avoidProducts = List.of(selection);
    });
    // De nieuwe selectie mag ids bevatten waarvan we de naam nog niet
    // hebben (toegevoegd via een zoekterm) → die oplossen voor de chips.
    final names = await widget.products.namesFor(_avoidProducts);
    if (mounted) {
      setState(() {
        _avoidNames = {..._avoidNames, ...names};
      });
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final name = _name.text.trim();

    setState(() {
      _formError = null;
      _working = true;
    });
    try {
      if (_isEdit) {
        await widget.service.updateChild(
          widget.householdId,
          widget.child!.childId,
          name: name,
          birthDate: _birthDateIso,
          allergens: List.of(_allergens),
          // Te-venijden-producten (v0.1.22): de volledige werkselectie
          // versturen (tri-state `[]` = wissen).
          avoidProducts: List.of(_avoidProducts),
        );
      } else {
        await widget.service.createChild(
          widget.householdId,
          name: name,
          birthDate: _birthDateIso,
          allergens: List.of(_allergens),
          avoidProducts: List.of(_avoidProducts),
        );
      }
      if (!mounted) return;
      // Sluit; de roepende pagina ververs de lijst en toont de bevestiging.
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _formError = e.message;
        _working = false;
      });
    } on NetworkException {
      if (!mounted) return;
      setState(() {
        _formError = 'Gateway niet bereikbaar — check de server-URL.';
        _working = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _formError = 'Iets ging mis. Probeer het opnieuw.';
        _working = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppFormSheet(
      title: _isEdit ? 'Kind bewerken' : 'Kind toevoegen',
      subtitle: _isEdit
          ? 'Naam, geboortedatum, allergenen en te-venijden-producten van '
              '${widget.child!.name} bijwerken.'
          : 'Een profiel zonder account — aanwezigheid, allergenen en '
              'te-venijden-producten voor recepten en waarschuwingen.',
      actions: [
        TextButton(
          onPressed: _working ? null : () => Navigator.of(context).pop(false),
          child: const Text('Annuleren'),
        ),
        FilledButton.icon(
          onPressed: _working ? null : _submit,
          icon: _working
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(_isEdit ? Icons.save_outlined : Icons.add),
          label: Text(_isEdit ? 'Bewaren' : 'Toevoegen'),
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
              icon: Icons.child_care_outlined,
              hint: 'bijv. Jan',
              textInputAction: TextInputAction.next,
              validator: Validators.required(message: 'Geef het kind een naam.'),
            ),
          const SizedBox(height: 16),
          AppDateField(
            controller: _birthDateCtrl,
            label: 'Geboortedatum',
            icon: Icons.cake_outlined,
            hint: 'dd/mm/jjjj',
            helper: 'Optioneel',
            helpText: 'Kies de geboortedatum',
            allowClear: false,
            enabled: !_working,
            onChanged: (d) => setState(() => _birthDate = d),
          ),
          const SizedBox(height: 20),

          // ── Allergieën ───────────────────────────────────────────────
          AppSectionHeader(
            title: 'Allergieën',
            icon: Icons.health_and_safety,
            subtitle: 'Worden meegenomen in recept-suggesties en waarschuwingen.',
          ),
          const SizedBox(height: 8),
          AppChipRow(
            items: {for (final id in _allergens) id: _allergenNames[id] ?? id},
            avatars: {
              for (final id in _allergens) id: AllergenIcon(slug: id)
            },
            emptyText: 'Geen allergenen geregistreerd.',
            onRemoved: _removeAllergen,
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _working ? null : _openAllergenPicker,
              icon: const Icon(Icons.tune, size: 18),
              label: const Text('Allergenen beheren'),
            ),
          ),
          const SizedBox(height: 16),

          // ── Te vermijden producten (v0.1.22) ────────────────────────
          AppSectionHeader(
            title: 'Te vermijden producten',
            icon: Icons.no_meals_outlined,
            subtitle:
                'Globale producten uit de catalogus die de app overal uit '
                'de weg moet houden (recept-suggesties, boodschappenlijst).',
          ),
          const SizedBox(height: 8),
          AppChipRow(
            items: {
              for (final id in _avoidProducts) id: _avoidNames[id] ?? id
            },
            emptyText: 'Geen producten te vermijden.',
            onRemoved: _removeAvoidProduct,
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _working ? null : _openProductPicker,
              icon: const Icon(Icons.search_off, size: 18),
              label: const Text('Producten beheren'),
            ),
          ),
          if (_formError != null) ...[
            const SizedBox(height: 12),
            ErrorBox(message: _formError!),
          ],
          ],
        ),
      ),
    );
  }
}
