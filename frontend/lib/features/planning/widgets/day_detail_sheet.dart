import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/inventory/services/inventory_service.dart';
import 'package:frontend/features/inventory/widgets/add_item_sheet.dart';
import 'package:frontend/features/planning/models/planning.dart';
import 'package:frontend/features/planning/services/planning_service.dart';
import 'package:frontend/features/recipes/models/recipe.dart';
import 'package:frontend/features/recipes/services/recipe_service.dart';
import 'package:frontend/features/settings/models/storage_location.dart';
import 'package:frontend/features/settings/services/product_catalog_service.dart';
import 'package:frontend/features/settings/services/storage_location_service.dart';
import 'meal_rating_sheet.dart';
import 'suggestions_sheet.dart';

/// Detail voor één dag van de bewaakte week (API.md §5): het geplande
/// hoofdgerecht + dessert beheren (kies/wijzig/verwijder via
/// `meals`-CRUD, de recept-keuze uit `GET /planning/suggestions`) en de
/// **afwezigheden** van die dag instellen — wie is afwezig (de
/// aangevinkte profielen; niets aangevinkt = iedereen aanwezig) — via
/// `PATCH /planning/presence/{date}` (volledige vervanging).
///
/// **Verleden is read-only (v0.1.38):** voor [date] < vandaag zijn
/// maaltijden niet te kiezen/wijzigen/verwijderen (de server weigert
/// eveneens met `400`); **rateren mag wél** — via de recipe-service
/// (`POST /recipes/{id}/ratings`, [MealRatingSheet]) — en op **vandaag**
/// mag bovendien een geplande maaltijd **restjes in de inventaris**
/// zetten ([AddItemSheet] in restje-modus, `PREPARED_MEAL` + `mealId`).
///
/// Pop't `true` na elke succesvolle wijziging — de pagina laadt de week
/// dan opnieuw op (de server is de bron van waarheid).
class DayDetailSheet extends StatefulWidget {
  const DayDetailSheet({
    super.key,
    required this.planning,
    required this.auth,
    required this.date,
    required this.main,
    required this.dessert,
    required this.absent,
    required this.profileNames,
  });

  final PlanningService planning;

  /// De sessie (tenant-context + `api`): voor de rating-call (recept-
  /// service) en de restjes-call (stock-service) — geen eigen endpoint.
  final AuthService auth;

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
  /// Vandaag (middernacht) — referentie voor de read-only-regel.
  DateTime get _today => DateTime.now().copyWith(
      hour: 0, minute: 0, second: 0, millisecond: 0, microsecond: 0);

  /// Dag is verstreken (v0.1.38): maaltijden read-only, raten mag wel.
  bool get _isPast {
    final d = parseIsoDate(widget.date);
    return d != null && d.isBefore(_today);
  }

  /// Dag is vandaag: read-only NIET, maar wél raten + restjes.
  bool get _isToday => widget.date == toIsoDate(_today);

  /// Ratentoegang: verstreken dagen én vandaag (niet toekomstig).
  bool get _canRate => _isPast || _isToday;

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
          if (_isPast)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Verleden: alleen-lezen — maaltijden niet wijzigen, '
                'rateren mag wel.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ),
          const SizedBox(height: 16),
          _section(theme, 'Hoofdgerecht'),
          if (widget.main != null)
            _mealSection(theme, widget.main!, MealType.main)
          else
            _emptyMeal(theme, MealType.main),
          const SizedBox(height: 20),
          _section(theme, 'Dessert'),
          if (widget.dessert != null)
            _mealSection(theme, widget.dessert!, MealType.dessert)
          else
            _emptyMeal(theme, MealType.dessert),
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

  /// De geplande maaltijd + acties: **Wijzig / Verwijder** (alleen
  /// toekomst/vandaag — verleden is read-only, v0.1.38), **Beoordeel**
  /// (verleden én vandaag) en **Restjes toevoegen** (alleen vandaag).
  Widget _mealSection(ThemeData theme, Meal meal, MealType type) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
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
              if (!_isPast) ...[
                TextButton(
                    onPressed: () => _pick(type, existing: meal),
                    child: const Text('Wijzig')),
                TextButton(
                  onPressed: () => _confirmDelete(meal),
                  child: Text(
                    'Verwijder',
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (_canRate)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: () => _rate(meal),
              icon: const Icon(Icons.star_border, size: 18),
              label: const Text('Beoordeel'),
            ),
          ),
        if (_isToday)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: () => _openLeftover(meal),
              icon: const Icon(Icons.inventory, size: 18),
              label: const Text('Restjes toevoegen'),
            ),
          ),
      ],
    );
  }

  /// Niet-geplande maaltijd: de keuzeknop (toekomst/vandaag) of een
  /// neutrale melding (verleden — er is niets te kiezen).
  Widget _emptyMeal(ThemeData theme, MealType type) {
    if (_isPast) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          'Geen ${type.label.toLowerCase()} gepland.',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.outline),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: FilledButton.tonal(
        onPressed: () => _pick(type, existing: null),
        child: Text(type == MealType.main
            ? 'Kies hoofdgerecht'
            : 'Voeg dessert toe'),
      ),
    );
  }

  /// Recept raten (v0.1.38): [MealRatingSheet] → dezelfde call als de
  /// recipe-service (`POST /recipes/{id}/ratings`). Geen wijziging aan
  /// de planning zelf → deze sheet blijft open (het rating-scherm
  /// toont zelf succes/fout).
  Future<void> _rate(Meal meal) async {
    await MealRatingSheet.show(
      context,
      auth: widget.auth,
      recipeId: meal.recipeId,
      mealName: meal.recipeSnapshotName,
    );
  }

  /// "Restjes toevoegen" (alleen vandaag, v0.1.38): de [AddItemSheet] in
  /// restje-modus, vooraf gevuld met de maaltijd — naam
  /// `"{gerecht} (restje)"`, het recept al gekoppeld en bij opslag
  /// `source.mealId` meegegeven (herleidbaar naar de geplande maaltijd;
  /// het vervaldefault +3d doet de sheet zelf).
  Future<void> _openLeftover(Meal meal) async {
    final context = this.context;
    List<StorageLocation> locations;
    try {
      locations =
          await StorageLocationService(widget.auth.api).locations();
    } on ApiException catch (e) {
      if (!context.mounted) return;
      AppSnackbar.showError(context, e.message);
      return;
    } catch (_) {
      if (!context.mounted) return;
      AppSnackbar.showError(context,
          'Opslaglocaties laden mislukte. Probeer het opnieuw.');
      return;
    }
    if (!context.mounted) return;
    await AddItemSheet.show(
      context,
      inventory: InventoryService(widget.auth.api),
      catalog: ProductCatalogService(widget.auth.api),
      recipes: RecipeService(widget.auth.api),
      locations: locations,
      onSaved: () {},
      initialRecipe: Recipe(
        id: meal.recipeId,
        global: false,
        name: meal.recipeSnapshotName,
      ),
      mealId: meal.id,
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
