import 'package:flutter/material.dart';

import 'package:frontend/core/data/api_client.dart';
import 'package:frontend/core/data/api_exception.dart';
import 'package:frontend/core/widgets/app_card.dart';
import 'package:frontend/core/widgets/app_loading_view.dart';
import 'package:frontend/core/widgets/app_snackbar.dart';
import 'package:frontend/core/widgets/error_box.dart';
import 'package:frontend/features/ai/services/ai_service.dart';
import 'package:frontend/features/planning/models/planning.dart';
import 'package:frontend/features/planning/services/planning_service.dart';
import 'suggestions_sheet.dart';

/// Weekmenu-voorstel-flow (API.md §5 + §8, v0.1.33):
///
/// 1. **Kies motor**: basis (deterministisch, `POST /planning/week-menu`)
///    óf AI (`POST /ai/suggest-menu` — alleen zichtbaar als het
///    huishouden een AI-instelling heeft).
/// 2. **Genereren**: loading met "Annuleer" (AI kan tot ~2 min duren;
///    annuleren breekt ook server-side af via `X-Request-Id`).
/// 3. **Voorstel**: 7 dagen met hoofdgerecht + eventueel dessert (alleen
///    op verjaardagsdagen), de veiligheid-hint ([WeekMenuProposal.
///    excludedCount]) en per dag optionele AI-[WeekMenuDay.reason].
///    Per dag "Wijzig" (uit die dag's veilig voorstel,
///    `GET /planning/suggestions`). Op een dag met een **afwezige
///    jarige** vraagt de sheet expliciet "alsnog een dessert?" en
///    onthoudt het antwoord zolang het voorstel open is.
/// 4. **"Pas toe"** → `POST /planning/week-menu/apply` (atoom, het
///    7-daags venster vervangen); pop't `true` na succes.
///
/// De sheet is `isDismissible: false` bij de call-site: een buiten-klik
/// mag de lopende (AI-)generatie niet verwezen.
class MenuProposalSheet extends StatefulWidget {
  const MenuProposalSheet({
    super.key,
    required this.planning,
    required this.ai,
    required this.from,
    this.aiAvailable = false,
    this.profileNames = const {},
  });

  final PlanningService planning;
  final AiService ai;

  /// Eerste dag van het venster (ISO `YYYY-MM-DD`).
  final String from;

  /// `true` als het huishouden een AI-instelling heeft
  /// (`GET /ai/settings` → `configured`); anders alleen de basis-motor.
  final bool aiAvailable;

  final Map<String, String> profileNames;

  @override
  State<MenuProposalSheet> createState() => _MenuProposalSheetState();
}

enum _Phase { choose, loading, error, proposal }

class _MenuProposalSheetState extends State<MenuProposalSheet> {
  _Phase _phase = _Phase.choose;
  bool _useAi = false;
  Object? _error;
  WeekMenuProposal? _proposal;

  /// Annuleersignaal van de lopende generatie (beide motoren).
  CancelSignal? _signal;

  /// "Alsnog een dessert?"-keuzes per dag (datum → `true` = houden):
  /// alleen voor dagen met `birthdayAbsent` + een voorgesteld dessert.
  /// Leeg = nog niet beantwoord → standaard houden (het voorstel staat
  /// er immers in).
  final Map<String, bool> _dessertKeuze = {};

  bool _applying = false;

  String _name(String profileId) =>
      widget.profileNames[profileId] ?? profileId;

  // ── Acties ────────────────────────────────────────────────────────────

  Future<void> _generate() async {
    setState(() {
      _phase = _Phase.loading;
      _error = null;
    });
    final signal = CancelSignal();
    _signal = signal;
    try {
      final proposal = _useAi && widget.aiAvailable
          ? await widget.ai.suggestMenu(from: widget.from, cancel: signal)
          : await widget.planning.generateWeekMenu(from: widget.from);
      if (!mounted) return;
      _dessertKeuze.clear();
      setState(() {
        _proposal = proposal;
        _phase = _Phase.proposal;
      });
    } on RequestCancelledException {
      // De gebruiker koos expliciet "Annuleer" → geen fout, terug naar
      // de keuzefase.
      if (!mounted) return;
      setState(() => _phase = _Phase.choose);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _phase = _Phase.error;
      });
    } finally {
      _signal = null;
    }
  }

  /// "Wijzig" per dag: die dag's veilig voorstel (`suggestions`) en de
  /// geselecteerde optie in het voorstel vervangen. De AI-[reason] van
  /// die dag vervalt dan (hij beschreef het vorige gerecht).
  Future<void> _swap(MealType type, int dayIndex) async {
    final day = _proposal!.days[dayIndex];
    final context = this.context;
    final picked = await showModalBottomSheet<RankedRecipe>(
      context: context,
      builder: (_) => SuggestionsSheet(
        planning: widget.planning,
        date: day.date,
        type: type,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      final days = [..._proposal!.days];
      final updated = switch (type) {
        MealType.main => day.copyMain(picked),
        MealType.dessert => day.copyDessert(picked),
      };
      days[dayIndex] = updated;
      _proposal = _proposal!.copyWithDays(days);
    });
  }

  /// "Pas toe" → `POST /planning/week-menu/apply`.
  Future<void> _apply() async {
    final proposal = _proposal;
    if (proposal == null || _applying) return;
    final context = this.context;
    setState(() => _applying = true);
    try {
      await widget.planning.applyWeekMenu(
        from: proposal.from,
        meals: [
          for (final day in proposal.days) ...[
            if (day.main != null)
              ApplyMealEntry(
                date: day.date,
                recipeId: day.main!.recipeId,
                type: MealType.main.toApi,
              ),
            if (day.dessert != null && _dessertKeuze[day.date] != false)
              ApplyMealEntry(
                date: day.date,
                recipeId: day.dessert!.recipeId,
                type: MealType.dessert.toApi,
              ),
          ],
        ],
      );
      if (!context.mounted) return;
      AppSnackbar.showSuccess(context, 'Weekmenu gepland.');
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!context.mounted) return;
      AppSnackbar.showError(context, e.message);
    } catch (_) {
      if (!context.mounted) return;
      AppSnackbar.showError(
          context, 'Het weekmenu kon niet gepland worden. Probeer opnieuw.');
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  void _dessertDecision(String date, bool keep) {
    setState(() => _dessertKeuze[date] = keep);
  }

  String _message(Object e) {
    if (e is ApiException) return e.message;
    if (e is NetworkException) return e.message;
    return 'Het weekmenu kon niet gegenereerd worden.';
  }

  // ── UI ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = switch (_phase) {
      _Phase.choose => _choosePhase(theme),
      _Phase.loading => _loadingPhase(theme),
      _Phase.error => _errorPhase(theme),
      _Phase.proposal => _proposalPhase(theme),
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Expanded(child: body),
          if (_phase == _Phase.choose)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Annuleren'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: _generate,
                    child: const Text('Genereer'),
                  ),
                ],
              ),
            ),
          if (_phase == _Phase.error)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Sluiten'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: _generate,
                    child: const Text('Opnieuw proberen'),
                  ),
                ],
              ),
            ),
          if (_phase == _Phase.proposal)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  TextButton(
                    onPressed: _applying
                        ? null
                        : () => Navigator.of(context).pop(false),
                    child: const Text('Sluiten'),
                  ),
                  const Spacer(),
                  Expanded(
                    child: FilledButton(
                      onPressed: _applying ? null : _apply,
                      child: _applying
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Pas toe'),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ── Fase: motor kiezen ────────────────────────────────────────────────

  Widget _choosePhase(ThemeData theme) {
    final daysLabel = _weekRangeLabel();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Nieuw weekmenu',
            style: theme.textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w600)),
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 12),
          child: Text(
            'Voor de week van $daysLabel. Veilig voor iedereen die er '
            'is: allergenen en te vermijden producten worden strikt '
            'uitgesloten.',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ),
        _modeCard(
          theme,
          icon: Icons.auto_awesome,
          title: 'Basis (deterministisch)',
          subtitle:
              'Direct berekend: veilig + best beoordeeld, verjaardag '
              'telt dubbel.',
          selected: !_useAi,
          onSelect: () => setState(() => _useAi = false),
        ),
        if (widget.aiAvailable)
          _modeCard(
            theme,
            icon: Icons.auto_awesome,
            title: 'AI',
            subtitle:
                'Kiest uit de veilige opties en verklaart per dag waarom. '
                'Duurt iets langer.',
            selected: _useAi,
            onSelect: () => setState(() => _useAi = true),
          ),
      ],
    );
  }

  Widget _modeCard(
    ThemeData theme, {
    required IconData icon,
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onSelect,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        radius: 12,
        padding: const EdgeInsets.all(12),
        onTap: onSelect,
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: selected ? theme.colorScheme.primary : theme.colorScheme.outline,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w600)),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.outline),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Fase: loading ─────────────────────────────────────────────────────

  Widget _loadingPhase(ThemeData theme) {
    return Column(
      children: [
        const SizedBox(height: 24),
        const AppLoadingView(
            message:
                'Weekmenu wordt samengesteld op basis van jullie '
                'voorkeuren en veiligheidsregels…'),
        const SizedBox(height: 24),
        Align(
          alignment: Alignment.center,
          child: TextButton(
            onPressed: () => _signal?.cancel(),
            child: const Text('Annuleer'),
          ),
        ),
      ],
    );
  }

  // ── Fase: fout ────────────────────────────────────────────────────────

  Widget _errorPhase(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        children: [
          ErrorBox(message: _message(_error!)),
          const SizedBox(height: 12),
          Text(
            'Je bestaande planning is niet aangeraakt.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ],
      ),
    );
  }

  // ── Fase: voorstel ────────────────────────────────────────────────────

  Widget _proposalPhase(ThemeData theme) {
    final proposal = _proposal!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Voorstel: ${_weekRangeLabel()}',
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w600)),
            ),
            TextButton(
              onPressed: _generate,
              child: const Text('Opnieuw'),
            ),
          ],
        ),
        if (proposal.excludedCount > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Icon(Icons.shield_outlined,
                    size: 16, color: theme.colorScheme.tertiary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${proposal.excludedCount} recepten uitgesloten wegens '
                    'allergenen of te vermijden producten.',
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.tertiary),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: ListView(
            children: [
              for (var i = 0; i < proposal.days.length; i++)
                _proposalDayCard(theme, proposal.days[i], i),
            ],
          ),
        ),
      ],
    );
  }

  Widget _proposalDayCard(ThemeData theme, WeekMenuDay day, int index) {
    final dayLabel = formatDayName(day.date);
    final birthdayNames =
        [for (final id in day.birthday) _name(id)].join(', ');
    final dessert = day.dessert;
    final dessertKept = _dessertKeuze[day.date] != false;

    final children = <Widget>[
      Row(
        children: [
          Expanded(child: Text(dayLabel)),
          if (day.birthday.isNotEmpty)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.cake_outlined,
                    size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    birthdayNames,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium
                        ?.copyWith(color: theme.colorScheme.primary),
                  ),
                ),
              ],
            ),
        ],
      ),
      const SizedBox(height: 8),
      // Hoofdgerecht
      Row(
        children: [
          Icon(Icons.restaurant_menu, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              day.main?.name ?? 'Geen veilig hoofdgerecht',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: day.main == null ? theme.colorScheme.outline : null,
              ),
            ),
          ),
          TextButton(
            onPressed: day.main == null
                ? null
                : () => _swap(MealType.main, index),
            child: const Text('Wijzig'),
          ),
        ],
      ),
      // Dessert (alleen op verjaardagsdagen; vóórn de vraag)
      if (dessert != null)
        Row(
          children: [
            Icon(Icons.icecream_outlined, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                dessertKept ? dessert.name : 'Dessert overgeslagen',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: dessertKept ? null : theme.colorScheme.outline,
                  fontStyle: dessertKept ? null : FontStyle.italic,
                ),
              ),
            ),
            if (dessertKept)
              TextButton(
                onPressed: () => _swap(MealType.dessert, index),
                child: const Text('Wijzig'),
              ),
          ],
        ),
      // Vraag: jarige afwezig → "alsnog een dessert?"
      if (dessert != null && day.birthdayAbsent)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: _dessertQuestion(theme, day.date),
        ),
      // Warnings (bv. "niet controleerbaar op allergenen" / geen recept)
      if (day.warnings.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              Icon(Icons.warning_amber_rounded,
                  size: 16, color: theme.colorScheme.tertiary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  day.warnings.join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.tertiary),
                ),
              ),
            ],
          ),
        ),
      // AI-reden
      if (day.reason != null && day.reason!.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            day.reason!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.outline,
              fontStyle: FontStyle.italic,
            ),
          ),
        ),
    ];

    return AppCard(
      radius: 12,
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  /// Inline-vraag bij een afwezige jarige met een voorgesteld dessert:
  /// het antwoord wordt per dag onthouden zolang het voorstel open is.
  Widget _dessertQuestion(ThemeData theme, String date) {
    final decision = _dessertKeuze[date];
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: decision == null
          ? Row(
              children: [
                Icon(Icons.event_busy,
                    size: 16, color: theme.colorScheme.tertiary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'De jarige is die dag afwezig. Alsnog een dessert?',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                TextButton(
                  onPressed: () => _dessertDecision(date, true),
                  child: const Text('Ja, graag'),
                ),
                TextButton(
                  onPressed: () => _dessertDecision(date, false),
                  child: const Text('Nee, skip'),
                ),
              ],
            )
          : Text(
              decision ? 'Dessert blijft in het menu.' : 'Dessert overgeslagen.',
              style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline),
            ),
    );
  }

  /// "ma 22 dec" (eerste dag van het venster) voor de koppen; de
  /// localizations leveren NL-namen in de app, [formatDayName] valt
  /// terug op ingebouwde NL-namen zonder delegates.
  String _weekRangeLabel() => formatDayName(widget.from);
}

// ── Extensies op het voorstel (wissen: kopie-eruit, de server is de bron
//    van waarheid na `apply`) ───────────────────────────────────────────

extension on WeekMenuProposal {
  WeekMenuProposal copyWithDays(List<WeekMenuDay> days) => WeekMenuProposal(
        from: from,
        safeCount: safeCount,
        excludedCount: excludedCount,
        days: days,
      );
}

extension on WeekMenuDay {
  WeekMenuDay copyMain(RankedRecipe main) => WeekMenuDay(
        date: date,
        birthday: birthday,
        birthdayAbsent: birthdayAbsent,
        main: main,
        dessert: dessert,
        warnings: warnings,
        reason: null, // de oude reden beschreef het vorige gerecht
      );

  WeekMenuDay copyDessert(RankedRecipe dessert) => WeekMenuDay(
        date: date,
        birthday: birthday,
        birthdayAbsent: birthdayAbsent,
        main: main,
        dessert: dessert,
        warnings: warnings,
        reason: null,
      );
}
