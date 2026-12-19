import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/features/planning/models/planning.dart';
import 'package:frontend/features/planning/services/planning_service.dart';
import 'suggestions_sheet.dart';

/// Detail voor één dag van de bewaakte week (API.md §5): het geplande
/// hoofdgerecht + dessert beheren (kies/wijzig/verwijder via
/// `meals`-CRUD, de recept-keuze uit `GET /planning/suggestions`) en de
/// **afwezigheden** van die dag instellen — wie is afwezig (de
/// aangevinkte profielen; niets aangevinkt = iedereen aanwezig) — via
/// `PATCH /planning/presence/{date}` (volledige vervanging).
///
/// Pop't `true` na elke succesvolle wijziging — de pagina laadt de week
/// dan opnieuw op (de server is de bron van waarheid).
class DayDetailSheet extends StatefulWidget {
  const DayDetailSheet({
    super.key,
    required this.planning,
    required this.date,
    required this.main,
    required this.dessert,
    required this.absent,
    required this.profileNames,
  });

  final PlanningService planning;

  /// `YYYY-MM-DD`.
  final String date;

  final Meal? main;
  final Meal? dessert;

  /// Huidig afwezig (leeg = iedereen aanwezig).
  final List<String> absent;

  /// Profiel-id → naam (leden + kinderen; insertievolgorde =
  /// leden eerst, daarna kinderen).
  final Map<String, String> profileNames;

  @override
  State<DayDetailSheet> createState() => _DayDetailSheetState();
}

class _DayDetailSheetState extends State<DayDetailSheet> {
  /// Afwezig per dag (lokaal state; "Opslaan" stuurt het complete set).
  late final Set<String> _absent = widget.absent.toSet();

  /// Gewijzigd = de sets verschillen (lengte óf een nieuw id). De vorige
  /// versie keek of lokaal-afwezig *in* de origineel-afwezig zat →
  /// altijd "dirty" zodra de dag al een afwezig had (de opslaan-knop
  /// stond dan direct aan zonder wijziging).
  bool get _presenceDirty => _absent.length != widget.absent.length ||
      _absent.any((id) => !widget.absent.contains(id));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dayLabel = formatDayName(widget.date);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            dayLabel,
            style: theme.textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          _section(theme, 'Hoofdgerecht'),
          if (widget.main != null)
            _mealActions(theme, widget.main!, MealType.main),
          if (widget.main == null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton.tonal(
                onPressed: () => _pick(MealType.main, existing: null),
                child: const Text('Kies hoofdgerecht'),
              ),
            ),
          const SizedBox(height: 20),
          _section(theme, 'Dessert'),
          if (widget.dessert != null)
            _mealActions(theme, widget.dessert!, MealType.dessert),
          if (widget.dessert == null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton.tonal(
                onPressed: () => _pick(MealType.dessert, existing: null),
                child: const Text('Voeg dessert toe'),
              ),
            ),
          const SizedBox(height: 20),
          _section(theme, 'Afwezigheden'),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Vink aan wie die dag afwezig is; niets aangevinkt = '
              'iedereen aanwezig.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
          if (widget.profileNames.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Geen profielen gevonden in dit huishouden.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
            )
          else
            Column(
              children: [
                for (final entry in widget.profileNames.entries)
                  CheckboxListTile(
                    dense: true,
                    title: Text(entry.value),
                    value: _absent.contains(entry.key),
                    onChanged: (checked) {
                      setState(() {
                        if (checked == true) {
                          _absent.add(entry.key);
                        } else {
                          _absent.remove(entry.key);
                        }
                      });
                    },
                  ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FilledButton(
                    onPressed: _presenceDirty ? _savePresence : null,
                    child: const Text('Afwezigheden opslaan'),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _section(ThemeData theme, String title) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          title,
          style: theme.textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
      );

  /// De geplande maaltijd + actierij (Wijzig / Verwijder).
  Widget _mealActions(ThemeData theme, Meal meal, MealType type) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              meal.recipeSnapshotName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(onPressed: () => _pick(type, existing: meal),
              child: const Text('Wijzig')),
          TextButton(
            onPressed: () => _confirmDelete(meal),
            child: Text(
              'Verwijder',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        ],
      ),
    );
  }

  /// Recept-keuze ([SuggestionsSheet]) → vervoegen: bestaande maaltijd
  /// `updateMeal` (zelfde dag), anders `createMeal`. Pop't daarna `true`
  /// (de pagina herlaadt de week).
  Future<void> _pick(MealType type, {required Meal? existing}) async {
    final context = this.context;
    final picked = await showModalBottomSheet<RankedRecipe>(
      context: context,
      builder: (_) => SuggestionsSheet(
        planning: widget.planning,
        date: widget.date,
        type: type,
      ),
    );
    if (picked == null || !mounted) return;

    try {
      if (existing != null) {
        await widget.planning
            .updateMeal(existing.id, recipeId: picked.recipeId);
      } else {
        await widget.planning.createMeal(
          date: widget.date,
          recipeId: picked.recipeId,
          type: type,
        );
      }
    } on ApiException catch (e) {
      if (!context.mounted) return;
      AppSnackbar.showError(context, e.message);
      return;
    } catch (_) {
      if (!context.mounted) return;
      AppSnackbar.showError(context,
          '${type.label} kiezen mislukte. Probeer het opnieuw.');
      return;
    }
    if (!context.mounted) return;
    AppSnackbar.showSuccess(
        context, '${type.label} voor ${widget.date} gepland.');
    Navigator.of(context).pop(true);
  }

  /// Bevestiging + `DELETE /planning/meals/{id}`.
  Future<void> _confirmDelete(Meal meal) async {
    final context = this.context;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Maaltijd verwijderen?'),
        content: Text('"${meal.recipeSnapshotName}" wordt uit '
            '${widget.date} verwijderd.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Annuleren')),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Verwijderen'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await widget.planning.deleteMeal(meal.id);
    } on ApiException catch (e) {
      if (!context.mounted) return;
      AppSnackbar.showError(context, e.message);
      return;
    } catch (_) {
      if (!context.mounted) return;
      AppSnackbar.showError(context,
          'Verwijderen mislukte. Probeer het opnieuw.');
      return;
    }
    if (!context.mounted) return;
    AppSnackbar.showSuccess(
        context, '"${meal.recipeSnapshotName}" verwijderd.');
    Navigator.of(context).pop(true);
  }

  /// `PATCH /planning/presence/{date}` (volledige vervanging) → pop `true`.
  Future<void> _savePresence() async {
    final context = this.context;
    try {
      await widget.planning
          .patchPresence(widget.date, _absent.toList());
    } on ApiException catch (e) {
      if (!context.mounted) return;
      AppSnackbar.showError(context, e.message);
      return;
    } catch (_) {
      if (!context.mounted) return;
      AppSnackbar.showError(context,
          'Afwezigheden opslaan mislukte. Probeer het opnieuw.');
      return;
    }
    if (!context.mounted) return;
    AppSnackbar.showSuccess(context, 'Afwezigheden opgeslagen.');
    Navigator.of(context).pop(true);
  }
}
