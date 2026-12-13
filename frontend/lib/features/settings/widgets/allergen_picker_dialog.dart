import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/auth/models/user.dart';
import 'package:frontend/features/settings/models/allergen_master.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/widgets/allergen_icon.dart';

/// Allergeen-kiesdialoog (API.md §4 + §3) als **bottom sheet**: kiest uit de
/// **masterlist** (EU-14, met voorbeelden als **subtitle** onder de naam) of
/// voegt een **eigen allergie** (vrije tekst) toe.
///
/// Bottom sheet (niet AlertDialog) die **meeschuift met de virtual
/// keyboard** op Android: de sheet staat een `viewInsets.bottom`-padding
/// boven de onderkant (dus nooit achter de toetsen) en de hoogte is
/// afgeleid van het *zichtbare* viewport (venster minus keyboard), niet
/// van het volledige scherm. De kieslijst vult de resterende ruimte
/// (`Expanded`) — met een AlertDialog ging dit overflowen zodra het
/// zoekveld focus kreeg (zie [build]).
///
/// Het zoekveld filtert de lijst **live**; een leeg veld = géén filter
/// (alle rijen). Geen enkele match toont een melding, geen lege lijst.
///
/// Selecteren én **deselecteren** kan hier: een item aanklikken toogledt
/// het (ook items die al in het profiel staan). Retourneert de
/// **volledige nieuwe selectie** (`List<Allergen>?`); `null` = gesloten
/// zonder wijzigingen ("Annuleren").
///
/// Eigen allergieën (customText) uit het profiel staan bovenaan de lijst
/// (sectie "Mijn eigen allergieën") en kunnen daar eveneens afgehaakt
/// worden; verwijderen kan ook via de chips op het profielscherm (X).
class AllergenPickerDialog extends StatefulWidget {
  const AllergenPickerDialog({
    super.key,
    required this.service,
    required this.selected,
  });

  /// Bron van de masterlist (`GET /recipes/allergens`).
  final AllergenMasterService service;

  /// De huidige selectie van het profiel. De dialoog begint ermee en
  /// retourneert de volledige (mogelijk gewijzigde) selectie.
  final List<Allergen> selected;

  @override
  State<AllergenPickerDialog> createState() => _AllergenPickerDialogState();
}

class _AllergenPickerDialogState extends State<AllergenPickerDialog> {
  final TextEditingController _search = TextEditingController();
  final TextEditingController _custom = TextEditingController();

  List<AllergenMaster>? _master;
  Object? _loadError;
  bool _loading = true;

  /// Werkselectie: begint bij [widget.selected], toogledt per tap.
  late final List<Allergen> _selection = List.of(widget.selected);

  /// Eigen allergieën die als rij in de lijst getoond worden: die uit het
  /// profiel, plus alles wat tijdens deze dialoog toegevoegd is.
  late final List<Allergen> _customs = widget.selected
      .where((a) => a.customText != null)
      .toList();

  String? _customError;

  /// Keys van de werkselectie (toggle-toestand + "Klaar"-bepaling).
  Set<String> get _selectionKeys => _selection.map(AllergenKey.key).toSet();

  bool get _changed {
    final now = _selectionKeys;
    final then = widget.selected.map(AllergenKey.key).toSet();
    return now.length != then.length || now.difference(then).isNotEmpty;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _custom.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await widget.service.listAllergens();
      if (!mounted) return;
      setState(() {
        _master = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e;
        _loading = false;
      });
    }
  }

  /// Toggle: item uit het profiel aanklikken haalt het uit de selectie,
  /// afvinken voegt het toe (geldt voor masterlist- én eigen allergieën).
  void _toggle(Allergen a) {
    final key = AllergenKey.key(a);
    setState(() {
      if (_selectionKeys.contains(key)) {
        _selection.removeWhere((x) => AllergenKey.key(x) == key);
      } else {
        _selection.add(a);
      }
    });
  }

  void _addCustom() {
    final text = _custom.text.trim();
    if (text.isEmpty) {
      setState(
        () => _customError = 'Vul een naam in, bijv. "Lactose" of "Kip".',
      );
      return;
    }
    final candidate = Allergen(customText: text);
    // Al bekend (in het profiel of al toegevoegd): géén duplicaat maken —
    // herselecteer de bestaande rij (case-insensitief op de customText).
    String? knownKey;
    for (final a in _customs) {
      if (AllergenKey.key(a) == AllergenKey.key(candidate)) {
        knownKey = AllergenKey.key(a);
        break;
      }
    }
    if (knownKey != null) {
      setState(() {
        if (!_selectionKeys.contains(knownKey)) {
          _selection.add(candidate);
        }
        _custom.clear();
        _customError = null;
      });
      return;
    }
    setState(() {
      _selection.add(candidate);
      _customs.add(candidate);
      _custom.clear();
      _customError = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final master = _master ?? const <AllergenMaster>[];
    final query = _search.text.trim().toLowerCase();

    /// Zoeken filtert zowel de eigen allergieën als de masterlist.
    final customRows = query.isEmpty
        ? _customs
        : _customs
              .where((a) => (a.customText ?? '').toLowerCase().contains(query))
              .toList();
    final masterRows = query.isEmpty
        ? master
        : master.where((e) => e.name.toLowerCase().contains(query)).toList();

    /// Rijen voor de kieslijst: eerst de eigen allergieën (indien aanwezig),
    /// dan de EU-14 masterlist.
    final rows = <Widget>[];
    if (customRows.isNotEmpty) {
      rows.add(_sectionHeader(context, 'Mijn eigen allergieën'));
      for (final a in customRows) {
        final selected = _selectionKeys.contains(AllergenKey.key(a));
        rows.add(
          _pickerRow(
            context,
            title: a.label,
            allergen: a,
            selected: selected,
            onTap: () => _toggle(a),
          ),
        );
      }
    }
    if (masterRows.isNotEmpty) {
      if (rows.isNotEmpty) {
        rows.add(_sectionHeader(context, 'Standaardlijst (EU-14)'));
      }
      for (final entry in masterRows) {
        final selected = _selectionKeys.contains(
          AllergenKey.key(Allergen(allergenId: entry.id)),
        );
        rows.add(
          _pickerRow(
            context,
            title: entry.name,
            subtitle: entry.examples.isEmpty ? null : entry.examples.join(', '),
            allergen: Allergen(allergenId: entry.id),
            selected: selected,
            onTap: () => _toggle(Allergen(allergenId: entry.id)),
          ),
        );
      }
    }

    /// Keyboard-hoogte: in edge-to-edge (Android 15+, Flutter-forced)
    /// rapporteert `viewInsets.bottom` het toetsenbord; bij legacy
    /// `adjustResize` is de window al gekrompt en zijn de insets 0.
    /// De sheet wordt dus **gepositioneerd** die hoogte boven de
    /// onderkant (bottom-padding) — nooit achter de keyboard — en de
    /// **hoogte** is afgeleid van het zichtbare viewport (venster
    /// MINUS keyboard), niet van het volledige scherm.
    final mq = MediaQuery.of(context);
    final keyboard = mq.viewInsets.bottom;
    final visible = mq.size.height - keyboard;
    // Met open keyboard is de gebruiker actief aan het zoeken → de sheet
    // mag dan groter uit de keyboard opkomen (75% van het zichtbare
    // viewport i.p.v. 55% zonder keyboard).
    final ratio = keyboard > 0 ? 0.75 : 0.55;
    final sheetHeight = (visible * ratio).clamp(320.0, 900.0);

    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: SizedBox(
        height: sheetHeight,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppTextField(
                controller: _search,
                label: 'Zoeken in de lijst',
                icon: Icons.search,
                hint: 'Bijv. noten of sesam',
                onChanged: (_) {
                  // Lijst direct meefilteren op elke toetsdruk (zonder dit
                  // pas na een andere rebuild).
                  setState(() {});
                },
              ),
              const SizedBox(height: 8),
              // Kieslijst: vult alle resterende hoogte (zie [sheetHeight]) —
              // met open keyboard blijft het dus zichtbaar onder het zoekveld.
              // Leeg filterveld = géén filter (alle rijen); géén match =
              // expliciete melding in plaats van een lege lijst.
              Expanded(
                child: _loading
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: CircularProgressIndicator(),
                        ),
                      )
                    : _loadError != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _errorMessage(_loadError!),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.error,
                                ),
                              ),
                              const SizedBox(height: 8),
                              FilledButton.tonal(
                                onPressed: _load,
                                child: const Text('Opnieuw proberen'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : rows.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            'Geen allergenen gevonden op "$query".',
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      )
                    : ListView(children: rows),
              ),
              const SizedBox(height: 12),
              Text(
                'Niet in de lijst? Voeg een eigen allergie toe:',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: AppTextField(
                      controller: _custom,
                      label: 'Eigen allergie',
                      error: _customError,
                      hint: 'Bijv. Lactose-intolerantie',
                      onSubmitted: (_) => _addCustom(),
                      onChanged: (_) {
                        if (_customError != null) {
                          setState(() => _customError = null);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: _addCustom,
                    icon: const Icon(Icons.add),
                    label: const Text('Toevoegen'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Annuleren'),
                  ),
                  FilledButton(
                    // "Klaar" alleen als er iets is verandert t.o.v. het profiel —
                    // "Annuleren" (of swipen weg) geeft de ongewijzigde selectie.
                    onPressed: _changed
                        ? () => Navigator.of(context).pop(List.of(_selection))
                        : null,
                    child: const Text('Klaar'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _errorMessage(Object e) {
    if (e is ApiException) return e.message;
    if (e is NetworkException) return e.message;
    return 'De allergenlijst kon niet geladen worden.';
  }

  /// Sectiekop in de kieslijst (eigen allergieën / standaardlijst).
  Widget _sectionHeader(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: Theme.of(context).colorScheme.outline,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  /// Een kiesbare rij: pictogram links (EU-14-emoji of fallback), naam
  /// (+ optionele voorbeeld-subtitle), selectietoestand rechts.
  Widget _pickerRow(
    BuildContext context, {
    required String title,
    String? subtitle,
    required Allergen allergen,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return ListTile(
      dense: true,
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      // Pictogram per EU-14-slug; eigen allergie → fallback-icoon.
      leading: AllergenIcon(allergen: allergen, size: 20),
      trailing: Icon(
        selected ? Icons.check_circle : Icons.circle_outlined,
        size: 20,
        color: selected ? theme.colorScheme.primary : theme.colorScheme.outline,
      ),
      onTap: onTap,
    );
  }
}

/// Unieke key per allergen-referentie: masterlist-items op [Allergen.allergenId],
/// eigen allergieën op de (ge-trimmede) [Allergen.customText].
class AllergenKey {
  const AllergenKey._();

  static String key(Allergen a) =>
      a.allergenId ?? 'custom:${a.customText?.trim().toLowerCase() ?? ''}';
}
