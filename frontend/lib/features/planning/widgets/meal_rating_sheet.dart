import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/app_text_field.dart';
import 'package:frontend/core/widgets/star_rating_row.dart';
import 'package:frontend/features/auth/services/auth_service.dart';
import 'package:frontend/features/recipes/services/recipe_service.dart';
import 'package:frontend/features/settings/services/household_service.dart';

/// Eén optie in de "Beoordeel voor…"-selector (zelfde vorm als de
/// recipe-rating sectie): [id] `null` = de aanroeper zelf, anders een
/// kindprofiel-id; [label] = de toonbare naam.
class _ProfileOption {
  const _ProfileOption({required this.id, required this.label});

  final String? id;
  final String label;
}

/// Recept-rating voor een geplande maaltijd (v0.1.38): **dezelfde call**
/// als de recipe-service — `POST /recipes/{id}/ratings` (API.md §4) —
/// dus 1–5 sterren, een optionele opmerking en optioneel "namens"
/// een kindprofiel. De Planning krijgt hiermee raten zonder eigen
/// endpoint; de tenant-context blijft uit de gateway-headers komen.
///
/// Toonbaar op **verstreken** dagen (read-only maar raten mag) én
/// **vandaag**; niet op toekomstige dagen (de [DayDetailSheet] toont de
/// knop alleen dan). Pop't `true` na een succesvolle opslag.
class MealRatingSheet extends StatefulWidget {
  const MealRatingSheet({
    super.key,
    required this.auth,
    required this.recipeId,
    required this.mealName,
  });

  final AuthService auth;

  /// Het recept van de maaltijd (`Meal.recipeId`).
  final String recipeId;

  /// De snapshot-naam van de maaltijd (toonbaar in de sheet).
  final String mealName;

  /// Toont de sheet; pop't `true` na een succesvolle opslag.
  static Future<bool?> show(
    BuildContext context, {
    required AuthService auth,
    required String recipeId,
    required String mealName,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => MealRatingSheet(
        auth: auth,
        recipeId: recipeId,
        mealName: mealName,
      ),
    );
  }

  @override
  State<MealRatingSheet> createState() => _MealRatingSheetState();
}

class _MealRatingSheetState extends State<MealRatingSheet> {
  /// Gekozen aantal sterren (`null` = nog niet gekozen).
  int? _stars;

  /// Profiel vóór wie de rating geldt (`null` = de aanroeper zelf).
  String? _forProfileId;

  /// "Beoordeel voor…"-opties: jezelf (altijd) + de kindprofielen van
  /// het actieve huishouden (best-effort ophaling in [initState]).
  late final List<_ProfileOption> _options;

  final TextEditingController _comment = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final user = widget.auth.session.result?.user;
    _options = [
      _ProfileOption(id: null, label: user?.displayName ?? 'Zelf'),
    ];
    _loadChildren();
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  /// De kindprofielen van het actieve huishouden (best-effort: zonder
  /// die lijst is alleen "jezelf" selecteerbaar — de rating zelf blijft
  /// werken).
  Future<void> _loadChildren() async {
    final household = widget.auth.session.currentHousehold;
    if (household == null) return;
    try {
      final children =
          await HouseholdService(widget.auth.api).children(household.id);
      if (!mounted) return;
      setState(() {
        for (final child in children) {
          _options.add(_ProfileOption(id: child.childId, label: child.name));
        }
      });
    } catch (_) {
      // best-effort — de knop mag niet afhangen van de profiel-lijst.
    }
  }

  /// `POST /recipes/{id}/ratings` (upsert per huishouden + recept +
  /// profiel) → succes-snackbar + pop `true`.
  Future<void> _save() async {
    final stars = _stars;
    if (stars == null) {
      AppSnackbar.showWarning(
          this.context, 'Kies eerst een aantal sterren.');
      return;
    }
    if (_saving) return;
    final context = this.context;
    setState(() => _saving = true);
    try {
      await RecipeService(widget.auth.api).rateRecipe(
        widget.recipeId,
        value: stars,
        comment: _comment.text.trim().isEmpty ? null : _comment.text.trim(),
        forProfileId: _forProfileId,
      );
      if (!context.mounted) return;
      AppSnackbar.showSuccess(context, 'Rating opgeslagen.');
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!context.mounted) return;
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!context.mounted) return;
      AppSnackbar.showError(context, 'Raten mislukte. Probeer het opnieuw.');
    } finally {
      if (context.mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Beoordeel',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 12),
              child: Text(
                widget.mealName,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ),
            // Sterren 1–5 (v0.1.31-contract: `value` 1..5).
            Center(
              child: StarRatingRow(
                value: _stars ?? 0,
                onChanged: (v) => setState(() => _stars = v),
                size: 36,
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String?>(
              initialValue: _forProfileId,
              hint: const Text('Beoordeel voor…'),
              items: [
                for (final o in _options)
                  DropdownMenuItem<String?>(
                    value: o.id,
                    child: Text(o.label),
                  ),
              ],
              onChanged: (id) => setState(() => _forProfileId = id),
            ),
            const SizedBox(height: 12),
            AppTextField(
              controller: _comment,
              label: 'Opmerking (optioneel)',
              icon: Icons.comment_outlined,
              maxLines: 2,
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Rating opslaan'),
            ),
          ],
        ),
      ),
    );
  }
}
