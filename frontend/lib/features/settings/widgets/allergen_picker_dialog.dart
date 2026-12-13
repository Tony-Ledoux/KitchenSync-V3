import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/settings/models/allergen_master.dart';
import 'package:frontend/features/settings/services/allergen_master_service.dart';
import 'package:frontend/features/settings/widgets/allergen_icon.dart';

/// Allergeen-kiesdialoog (API.md §4, v0.1.14) als **bottom sheet**: kiest
/// uit de **masterlist** (EU-14, met voorbeelden als **subtitle** onder de
/// naam). Allergenen zijn alleen nog **masterlist-ids** — het
/// vrij-tekstveld "eigen allergie" bestaat niet meer.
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
/// **volledige nieuwe selectie** (`List<String>?` = allergen-ids);
/// `null` = gesloten zonder wijzigingen ("Annuleren").
class AllergenPickerDialog extends StatefulWidget {
  const AllergenPickerDialog({
    super.key,
    required this.service,
    required this.selected,
  });

  /// Bron van de masterlist (`GET /recipes/allergens`).
  final AllergenMasterService service;

  /// De huidige selectie van het profiel (masterlist-ids). De dialoog
  /// begint ermee en retourneert de volledige (mogelijk gewijzigde)
  /// selectie.
  final List<String> selected;

  @override
  State<AllergenPickerDialog> createState() => _AllergenPickerDialogState();
}

class _AllergenPickerDialogState extends State<AllergenPickerDialog> {
  final TextEditingController _search = TextEditingController();

  List<AllergenMaster>? _master;
  Object? _loadError;
  bool _loading = true;

  /// Werkselectie (allergen-ids): begint bij [widget.selected], toogledt
  /// per tap.
  late final List<String> _selection = List.of(widget.selected);

  Set<String> get _selectionKeys => _selection.toSet();

  bool get _changed {
    final now = _selectionKeys;
    final then = widget.selected.toSet();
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
  /// afvinken voegt het toe.
  void _toggle(String id) {
    setState(() {
      if (_selectionKeys.contains(id)) {
        _selection.removeWhere((x) => x == id);
      } else {
        _selection.add(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final master = _master ?? const <AllergenMaster>[];
    final query = _search.text.trim().toLowerCase();

    /// Zoeken filtert de masterlist op naam.
    final masterRows = query.isEmpty
        ? master
        : master.where((e) => e.name.toLowerCase().contains(query)).toList();

    /// Rijen voor de kieslijst: de EU-14 masterlist.
    final rows = <Widget>[];
    for (final entry in masterRows) {
      final selected = _selectionKeys.contains(entry.id);
      rows.add(
        _pickerRow(
          context,
          title: entry.name,
          subtitle:
              entry.examples.isEmpty ? null : entry.examples.join(', '),
          slug: entry.id,
          selected: selected,
          onTap: () => _toggle(entry.id),
        ),
      );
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

  /// Een kiesbare rij: pictogram links (EU-14-emoji of fallback), naam
  /// (+ optionele voorbeeld-subtitle), selectietoestand rechts.
  Widget _pickerRow(
    BuildContext context, {
    required String title,
    String? subtitle,
    required String slug,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return ListTile(
      dense: true,
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      // Pictogram per EU-14-slug; onbekende slug → fallback-icoon.
      leading: AllergenIcon(slug: slug, size: 20),
      trailing: Icon(
        selected ? Icons.check_circle : Icons.circle_outlined,
        size: 20,
        color: selected ? theme.colorScheme.primary : theme.colorScheme.outline,
      ),
      onTap: onTap,
    );
  }
}
