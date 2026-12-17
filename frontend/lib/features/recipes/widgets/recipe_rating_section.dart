import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_confirm_dialog.dart';
import 'package:frontend/core/widgets/app_section_header.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/settings/services/household_service.dart';

import '../models/recipe_rating.dart';
import '../services/recipe_service.dart';

/// Eén optie in de "Beoordeel voor…" selector: het profiel vóór wie de
/// rating geldt ([id]: `null` = de aanroeper zelf, anders een
/// kindprofiel-id) + de toonbare naam ([label]).
class RatingProfileOption {
  const RatingProfileOption({required this.id, required this.label});

  final String? id;
  final String label;
}

/// **Beoordelingen**-sectie voor een recept (API.md §4, v0.1.31), ingebed
/// in het [recipe-detail-scherm](recipe_detail_sheet.dart) — zowel voor
/// eigen als catalogus-recepten (ratings zijn de huishoudensvoorkeur die
/// planning-service later consument).
///
/// - Gemiddelde + aantal ratings in het huishouden,
/// - "Beoordeel voor…": **jezelf** of **namens een kind** (ouder rateert
///   vóór het kind — kindprofielen hebben géén account),
/// - 1..5 sterren + optionele opmerking (één stem per profiel: herhaald
///   opslaan = upsert, nooit een tweede record),
/// - de bestaande ratingen per profiel (naam + sterren + opmerking) met
///   een verwijder-actie per rij.
///
/// Alle ophalingen zijn **best-effort**: een mislukte call mag de
/// detail-weergave niet breken — de sectie toont dan alleen de invoer.
class RecipeRatingSection extends StatefulWidget {
  const RecipeRatingSection({
    super.key,
    required this.recipeId,
    required this.service,
    required this.auth,
  });

  final String recipeId;

  /// Recipe-service (de 4 rating-endpoints, API.md §4).
  final RecipeService service;

  /// Sessie (actieve gebruiker + huishouden) — bron van "jezelf" en de
  /// kindprofielen; `null` huishouden = alleen "jezelf" is selecteerbaar.
  final AuthService auth;

  @override
  State<RecipeRatingSection> createState() => _RecipeRatingSectionState();
}

class _RecipeRatingSectionState extends State<RecipeRatingSection> {
  /// "Beoordeel voor…"-opties: altijd jezelf eerst, daarna de kinderen.
  List<RatingProfileOption> _options = const [];

  /// Geselecteerd profiel (default: jezelf = `id == null`).
  RatingProfileOption? _selected;

  /// Geselecteerde sterren; `0` = nog niet (her)gekozen.
  int _stars = 0;

  /// Opmerking (optioneel) bij de nieuwe rating.
  final TextEditingController _comment = TextEditingController();

  /// Gemiddelde + aantal in het huishouden (best-effort).
  RatingAverage? _average;

  /// De bestaande ratingen per profiel (best-effort).
  List<RecipeRating> _ratings = const [];

  bool _loading = true;
  bool _saving = false;
  bool _removing = false;

  /// Id van de profiel die net werd geselecteerd — bepaalt welk bestaand
  /// record wordt voorgeladen in de sterren/opmerking.
  String? get _selectedProfileId => _selected?.id;

  /// Het effectieve profiel-id dat de server opslaat: `null` selectie =
  /// de aanroeper zelf (de server gebruikt dan de user-id uit de
  /// gateway-header; voor de lokale weergave vullen we hem in met de
  /// user-id uit de sessie).
  String? get _effectiveProfileId {
    final id = _selectedProfileId;
    if (id != null) return id;
    return widget.auth.session.result?.user.id;
  }

  @override
  void initState() {
    super.initState();
    _loadOptions();
    _loadData();
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  /// De "Beoordeel voor…"-opties bouwen: jezelf (altijd) + de kinderen van
  /// het actieve huishouden (best-effort via [HouseholdService]).
  Future<void> _loadOptions() async {
    final user = widget.auth.session.result?.user;
    final self = RatingProfileOption(
      id: null,
      label: user?.displayName ?? 'Zelf',
    );
    final options = <RatingProfileOption>[self];
    final household = widget.auth.session.currentHousehold;
    if (household != null) {
      try {
        final children = await HouseholdService(widget.auth.api)
            .children(household.id);
        for (final child in children) {
          options
              .add(RatingProfileOption(id: child.childId, label: child.name));
        }
      } catch (_) {
        // best-effort: zonder de kindlijst is alleen "jezelf" selecteerbaar.
      }
    }
    if (!mounted) return;
    setState(() {
      _options = options;
      _selected ??= self;
    });
  }

  /// Gemiddelde + bestaande ratingen ophalen (één pass, best-effort).
  Future<void> _loadData() async {
    try {
      final results = await Future.wait([
        widget.service.recipeRatingAverage(widget.recipeId),
        widget.service.recipeRatings(widget.recipeId),
      ]);
      if (!mounted) return;
      setState(() {
        _average = results[0] as RatingAverage;
        _ratings = results[1] as List<RecipeRating>;
      });
      _prefillFromRatings();
    } catch (_) {
      // best-effort: de sectie toont dan alleen de invoer (géén gemiddelde).
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// De bestaande rating van het geselecteerde profiel voorgelden in de
  /// sterren + opmerking (upsert-semantiek: dit veld toont wat er nu staat).
  void _prefillFromRatings() {
    final id = _effectiveProfileId;
    if (id == null) return;
    RecipeRating? existing;
    for (final r in _ratings) {
      if (r.profileId == id) {
        existing = r;
        break;
      }
    }
    setState(() {
      _stars = existing?.value ?? _stars;
      if (existing != null) _comment.text = existing.comment ?? '';
    });
  }

  /// Profiel-naam voor [profileId]: jezelf → je naam; kind → naam uit de
  /// optie-lijst; onoplosbaar → de id zelf (zelfde conventie als de
  /// ingrediënt-labels in [recipe_detail_sheet.dart]).
  String _profileName(String profileId) {
    final user = widget.auth.session.result?.user;
    if (user != null && profileId == user.id) {
      return '${user.displayName} (jezelf)';
    }
    for (final option in _options) {
      if (option.id == profileId) return option.label;
    }
    return profileId;
  }

  /// Opslaan (upsert per profiel): `POST /recipes/{id}/ratings`.
  Future<void> _save() async {
    if (_stars == 0 || _saving) return;
    setState(() => _saving = true);
    try {
      await widget.service.rateRecipe(
        widget.recipeId,
        value: _stars,
        comment: _comment.text,
        forProfileId: _selectedProfileId,
      );
      await _loadData();
      if (!mounted) return;
      AppSnackbar.showSuccess(context, 'Beoordeling opgeslagen.');
    } on ApiException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(
          context, 'Beoordeling opslaan mislukte. Probeer het opnieuw.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Een bestaande rating wissen (bevestiging + `DELETE /recipes/{id}/ratings`).
  Future<void> _confirmRemove(RecipeRating rating) async {
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'Beoordeling verwijderen?',
      message:
          'De beoordeling van ${_profileName(rating.profileId)} op dit '
          'recept wordt verwijderd.',
      confirmLabel: 'Verwijderen',
      danger: true,
    );
    if (!confirmed) return;

    setState(() => _removing = true);
    try {
      await widget.service.deleteRecipeRating(
        widget.recipeId,
        profileId: rating.profileId,
      );
      await _loadData();
      if (!mounted) return;
      AppSnackbar.showSuccess(context, 'Beoordeling verwijderd.');
    } on ApiException catch (e) {
      if (!mounted) return;
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.showError(
          context, 'Verwijderen mislukte. Probeer het opnieuw.');
    } finally {
      if (mounted) setState(() => _removing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: 'Beoordelingen',
          icon: Icons.star,
          subtitle:
              'Per huishoudenslid — voor jezelf of namens een kind.',
        ),
        const SizedBox(height: 8),
        // Gemiddelde (best-effort; nog onbekend = "nog niet beoordeeld").
        if (_loading)
          Text(
            'Beoordelingen laden…',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          )
        else if (_average != null && _average!.count > 0)
          Row(
            children: [
              Icon(
                Icons.star,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Text(
                'Gemiddeld ${_average!.average.toStringAsFixed(1)} sterren'
                ' (${_average!.count} ${_average!.count == 1 ? 'beoordeling' : 'beoordelingen'})',
                style: theme.textTheme.bodyMedium,
              ),
            ],
          )
        else
          Text(
            'Nog niet beoordeeld in dit huishouden.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        const SizedBox(height: 12),
        // "Beoordeel voor…": alleen zichtbaar als er meer dan één profiel
        // is (jezelf + minstens één kind) — anders is "jezelf" de enige.
        if (_options.length > 1) ...[
          DropdownButtonFormField<String?>(
            initialValue: _selectedProfileId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Beoordeel voor'),
            items: [
              for (final option in _options)
                DropdownMenuItem<String?>(
                  value: option.id,
                  child: Text(option.label),
                ),
            ],
            onChanged: (id) {
              setState(() {
                _selected =
                    _options.firstWhere((o) => o.id == id, orElse: () => _options.first);
              });
              _prefillFromRatings();
            },
          ),
          const SizedBox(height: 12),
        ],
        // Sterren (1..5) — tappable; 0 = nog niet gekozen.
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 1; i <= 5; i++)
              IconButton(
                key: ValueKey('star-$i'),
                tooltip: '$i ster${i == 1 ? '' : 'ren'}',
                padding: const EdgeInsets.symmetric(horizontal: 2),
                iconSize: 34,
                icon: Icon(
                  i <= _stars ? Icons.star : Icons.star_border,
                  color: i <= _stars
                      ? theme.colorScheme.primary
                      : theme.colorScheme.outline,
                ),
                onPressed: _saving
                    ? null
                    : () => setState(() => _stars = i),
              ),
            const SizedBox(width: 8),
          ],
        ),
        AppTextField(
          controller: _comment,
          label: 'Opmerking (optioneel)',
          hint: 'Bijv. "mooi, maar minder zout"',
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: (_stars == 0 || _saving) ? null : _save,
          icon: _saving
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check, size: 18),
          label: Text(_saving ? 'Opslaan…' : 'Beoordeling opslaan'),
        ),
        // Bestaande ratingen per profiel (naam + sterren + opmerking +
        // verwijder-actie). Alleen als er iets is én niet bezig.
        if (!_loading && _ratings.isNotEmpty) ...[
          const SizedBox(height: 16),
          for (final rating in _ratings)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _profileName(rating.profileId),
                          style: theme.textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        if (rating.comment != null &&
                            rating.comment!.isNotEmpty)
                          Text(
                            '“${rating.comment}”',
                            style: theme.textTheme.bodySmall
                                ?.copyWith(
                                    color: theme.colorScheme.outline),
                          ),
                      ],
                    ),
                  ),
                  // Mini-sterren (toonbaar aantal).
                  Flexible(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 1; i <= 5; i++)
                          Icon(
                            i <= rating.value ? Icons.star : Icons.star_border,
                            size: 16,
                            color: theme.colorScheme.primary,
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: ValueKey('remove-${rating.profileId}'),
                    tooltip: 'Beoordeling verwijderen',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.delete_outline, size: 20),
                    onPressed: _removing
                        ? null
                        : () => _confirmRemove(rating),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}
